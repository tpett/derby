# Spike M0.3a: serial read, agent part

**Verdict: YES, with two caveats.** ORSSerialPort 2.1.0 lists ports, reads and writes, sets baud and framing, and closes and reopens, all checked against a pty. The caveats show what a pty cannot prove:

1. **It will not open a pty by path through its public API.** `ORSSerialPort(path:)` returns `nil` for anything IOKit does not list as a serial service. The harness works around this with private access (below). That is fine for a test harness and wrong for the app. The app only opens real `/dev/cu.*` paths from `ORSSerialPortManager.availablePorts`.
2. **Unplug is not reported by ORSSerialPort for a pty.** `serialPortWasRemovedFromSystem` never fired when the master side closed. Its removal detection depends on IOKit and on `ENXIO` from the modem-line poll, and neither applies to a pty. The disconnect itself is detectable (see below). Whether the library's own USB unplug path works is the main thing M0.3b must settle.

Code: `spikes/m0-3a-serial/` (throwaway, never imported by the app).

- **ORSSerialPort version:** 2.1.0 (tag `2.1.0`, revision `58a8cc454304e22280f184c2d2e25ecb3d5a74c5`), resolved by SwiftPM with `from: "2.1.0"` and pinned in `Package.resolved`. The product is `ORSSerial`.
- **Toolchain:** macOS 26.7.3, Swift 6.3.3, Xcode 27.3 via `DEVELOPER_DIR`. The spike builds in Swift 5 language mode because the library's delegate is Objective-C and is not Sendable-annotated.

## Method

The spike is an executable that plays both sides. It creates a pty pair (`posix_openpt`, `grantpt`, `unlockpt`, `ptsname`). The slave (`/dev/ttysNNN`) stands in for the USB device node. The master stays in the harness and stands in for the timer. It prints PASS or FAIL per check and exits non-zero on any failure.

| # | Check | Result |
|---|---|---|
| 1 | `ORSSerialPortManager.shared().availablePorts` lists ports | PASS. On this Mac it lists `/dev/cu.Bluetooth-Incoming-Port` and `/dev/cu.debug-console`. A pty is not listed. |
| 2a | `ORSSerialPort(path:)` accepts a pty slave | **No.** It returns `nil`. |
| 2 | Open the pty slave by path (workaround) | PASS. `ORSSerialPort(device:)` with the IOKit root registry entry, then `setValue(slavePath, forKey: "path")`. Delegate gets `serialPortWasOpened`. |
| 3 | Bytes written to the master arrive via `didReceive` and are logged | PASS, including non-text bytes `00 FF 7F 80 0D` unchanged. |
| 4 | `send(_:)` reaches the master, logged as tx | PASS. |
| 5 | Baud 9600, 19200, 38400, 57600, 115200 and framing 7E2 and 8N1 apply | PASS. Verified by `tcgetattr` on the master. A pty shares its termios between both ends. This proves the settings reach the tty layer, not that a UART accepts them. |
| 6 | `close()` then `open()` on the same port object | PASS. Both delegate callbacks fire and rx works after reopen. |
| 7a | Master closed (unplug): does ORSSerialPort report it? | **No.** `serialPortWasRemovedFromSystem` does not fire and `isOpen` stays true. No new delegate error arrives on its own either. |
| 7a3 | `send` after unplug | PASS as a signal. It returns `false` and the delegate gets `NSPOSIXErrorDomain` 5 (EIO). |
| 7b | `poll()` on the port's file descriptor | PASS as a signal. `POLLHUP` is set and `read` returns 0. The descriptor is private; the spike gets it with `value(forKey: "fileDescriptor")`. |
| 7c | `close()` after the disconnect | PASS. `serialPortWasClosed` fires. |

Three consecutive runs all passed (23 PASS lines each).

### Noise to expect

On a pty, ORSSerialPort's 10 ms modem-line poll fails with `ENOTTY` (25) and sends `didEncounterError` every time, roughly 100 a second. I expect a real USB serial port not to do this, but that is **unverified until M0.3b**. The spike logs each distinct code once.

## Logging format

One line per event, which the M4 `TimerLog` can reuse as is:

```
<UTC ISO-8601 with ms> <rx|tx|evt> <n>B <hex bytes> |<printable ASCII, "." otherwise>|
<UTC ISO-8601 with ms> evt <free text>
```

Sample from a run:

```
2026-12-24T03:30:27.022Z evt availablePorts count=2 ["/dev/cu.Bluetooth-Incoming-Port", "/dev/cu.debug-console"]
2026-12-24T03:30:27.022Z evt pty slave /dev/ttys032
2026-12-24T03:30:27.023Z evt opened /dev/ttys032
2026-12-24T03:30:27.023Z rx 13B 48 45 4C 4C 4F 20 33 2E 30 30 31 0D 0A |HELLO 3.001..|
2026-12-24T03:30:27.023Z rx 5B 00 FF 7F 80 0D |.....|
2026-12-24T03:30:27.023Z tx 7B 52 45 53 45 54 0D 0A |RESET..|
2026-12-24T03:30:27.075Z evt closed /dev/ttys032
2026-12-24T03:30:27.076Z evt opened /dev/ttys032
2026-12-24T03:30:27.076Z rx 14B 41 46 54 45 52 20 52 45 4F 50 45 4E 0D 0A |AFTER REOPEN..|
2026-12-24T03:30:27.076Z evt closing pty master (simulated unplug)
2026-12-24T03:30:28.078Z evt pty fd=4 poll=1 POLLHUP=true read=0
2026-12-24T03:30:28.078Z evt send after unplug returned false
2026-12-24T03:30:28.078Z evt DISCONNECT detected (POLLHUP on port fd); app would now close() and start reconnect timer
2026-12-24T03:30:28.078Z evt closed /dev/ttys032
```

Timestamps come from the Mac clock when the delegate runs, so they trail the wire by the dispatch latency. Whether that is accurate enough for timing is not tested here and does not matter: the timer reports its own times.

## What this means for later slices

Only the pty results above are demonstrated. Everything marked *expected* or *untested* needs M0.3b.

### Signals the pty produced

| Signal | Source | Demonstrated on a pty |
|---|---|---|
| `POLLHUP` on the port's descriptor, and `read` returning 0 | the OS, needs the private fd | yes |
| `send` returns false and the delegate gets EIO (5) | ORSSerialPort | yes |
| `serialPortWasRemovedFromSystem`, `ORSSerialPortsWereDisconnected` | IOKit | **no**: never fired for a pty, and not tested on hardware |
| `ENXIO` from the modem-line poll | ORSSerialPort | **no**: a pty gives ENOTTY instead |

POLLHUP needs the private descriptor, so the app cannot rely on it. The public signals are the removal callbacks, `send` failure and a `didEncounterError` with EIO or ENXIO.

### Slice 4.3 (serial transport): events

Put the port behind a small protocol so tests inject bytes and disconnects without ORSSerialPort or a pty. The transport reports only three things upward: bytes received (logged as `rx`), bytes sent (logged as `tx`), and `disconnected(reason:)`. It emits `disconnected` once, on the first of: `serialPortWasRemovedFromSystem`, `ORSSerialPortsWereDisconnected` for its path, a failed `send`, or `didEncounterError` with EIO or ENXIO. After that it calls `close()` so the descriptor and read source are released, and ignores later errors until reopened. ENOTTY is logged only, never a disconnect. Which of these signals real hardware actually raises, and how soon, is **expected, unverified until M0.3b** (checklist step 8).

### Slice 4.2 (adapter and reconnect)

`timer-integration.md` says: on disconnect, show it on Race Control and retry every 2 seconds, without changing the heat. Mapping:

- The transport's `disconnected` becomes the adapter's `disconnected(reason:)` event. The engine shows it on Race Control. It does not change the heat status, results or pending times. A heat that was Armed or Running stays so, and the operator can type times or re-run.
- A 2 second timer drives retries. Each retry looks the path up again in `availablePorts`, because a real unplug may remove the port object, then calls `open()`. Success sends `connected` and clears the notice.
- **Demonstrated:** `close()` then `open()` on the same port object while the device is present (check 6), with rx working afterwards.
- **Untested:** any automatic reconnect after an unplug. That covers rediscovery in `availablePorts`, the path staying stable, reopen after the device returns, and the 2 second loop itself. The spike has no retry loop and a pty cannot be unplugged and replugged. M0.3b step 9 is the first real evidence.

## M0.3b status after the POSIX link (bead derby-4v7.6)

The app now opens ports with `PosixSerialLink`, not ORSSerialPort, so steps 3 and 4 and the ORSSerialPort callback rows above no longer apply. A pty pair drives the real link in `PosixSerialLinkTests`.

**Automated (pty, no hardware):** bytes in and out unchanged including `00 FF 7F 80 0D`; baud, data bits, parity, stop bits, raw mode and no flow control read back with `tcgetattr`; a second link refused with `EBUSY`; close ordering (`.closed` after every received byte), reopen, and the termios restored on close; the master closing reported as `.removed` once and the link still closing; a device node vanishing from its directory reported as `.removed`; a missing path reported as `ENOENT`; a profile adapter parsing results and reporting `Device removed`.

**Manual, needs the owner and a real device (still unverified):**

- Enumeration: the timer's chip appears as `/dev/cu.*` and passes the Bluetooth and debug-port filter.
- Exclusive open: `TIOCEXCL` makes a second program fail with `EBUSY`. A pty ignores it, so only the in-process refusal is tested.
- A nonstandard baud rate through `IOSSIOSPEED`, and that the adapter accepts each rate the timer needs.
- Unplug while open: the read ends with `ENXIO` or `EIO` (or `/dev` loses the node) and Race Control shows the disconnect, with no CPU spin (check Activity Monitor).
- Replug: the same path returns, the 2 second retry reconnects, and bytes flow. Try another USB port and a hub.
- Test connection and Timer Lab live capture against the real timer, then one full heat.

## Checklist for the owner: M0.3b (real USB serial device, POSIX app)

Run this with Derby itself, on the Mac that will run the event, with the timer (or any USB-serial device with a loopback). Nothing here is verified yet. Record each result in this file under an "M0.3b result" heading.

1. Plug the device in with the app closed. `ls /dev/cu.*` before and after. Record the path and the chip (FTDI, CH340, CP210x, PL2303 or other). If nothing appears, record the driver needed.
2. Open an event, give it a timer profile in Timer Lab, and choose the port under Timer & Display. Check it passes the Bluetooth and debug-port filter, and appears again after Refresh ports.
3. Choose Track timer (USB). Make the device send bytes. Do they reach the raw log as rx, including non-text bytes such as `00 FF 7F 80 0D`? Send (Test run, Arm) and confirm the device or loopback sees the tx bytes.
4. Framing, one profile each: 9600 8N1, 7E1, 8N2, and 19200, 38400, 57600, 115200. Record which the hardware accepts and whether received text is correct (wrong parity or stop bits show as garbage). Try one nonstandard baud (for example 31250) to exercise `IOSSIOSPEED`.
5. Flow control: confirm output is not held when the device asserts or drops CTS, DSR or DCD, and that XON/XOFF bytes (`11`, `13`) arrive as data.
6. DTR and HUPCL: observe and record, do not assume. Derby does not set DTR, RTS or HUPCL itself, so what happens depends on the settings the driver ends up with and on the chip. Record the effective termios (`stty -a -f /dev/cu.X` while connected, and the `HUPCL` flag), whether DTR rises when Derby opens the port and falls when it closes (a breakout box or the device's own behavior shows it), and whether the timer resets, changes mode or loses state on open, close or Test connection (which reconnects). A board that resets on open would break a heat in progress; if this happens, say so and the open path needs a change.
7. Exclusive open: with Derby connected, open the same path from another program (`screen /dev/cu.X`). It must fail with "busy". Quit Derby's connection and confirm the other program can open it.
8. Close and reopen with the device attached: Disconnect, then Track timer again. Bytes still flow.
9. **Unplug while connected.** Does Race Control show the disconnect within a second or two, with no crash and no CPU spin (Activity Monitor)? Does the heat status stay unchanged?
10. **Unplug and reconnect during an Armed heat, and again during a Running heat.** The heat must stay Armed or Running, results and pending times must be unchanged, and after replug the 2 second retry must reconnect. Then confirm a result for that heat still lands (or can be entered by hand).
11. Replug the same device: does the path stay the same, on the same USB port and on another? Does a replug while Derby is not connected and a later connect work?
12. Optional: repeat 3 and 9 through a USB hub, and with two devices plugged in at once.
13. Timer Lab live capture against the real timer: capture, stop, and confirm the profile test parses the bytes.
14. Write the results with a YES/NO verdict using the gate below.

### M0.3b acceptance gate

**YES requires all of these, on real hardware:**

- **A. Enumeration and open.** The device appears under `/dev/cu.*`, passes the filter, and opens (steps 1 and 2).
- **B. Byte integrity.** rx and tx match exactly at one working baud and framing (steps 3 and 4).
- **C. Close and reopen** with the device attached (step 8).
- **D. Observable unplug.** Unplugging while open is shown as a disconnect, with no crash and no sustained CPU spin, and a heat in progress is left alone (steps 9 and 10).
- **E. Recovery.** After replug the device is found at its path and bytes flow again, including after a replug during an Armed or Running heat (steps 10 and 11).
- **F. No surprise on open or close.** What DTR and HUPCL do on open and close is recorded, and none of it disturbs the timer (step 6).

**Changes to the verdict:**

- A **silent** unplug (no read error, no `.removed`, sends still succeed) fails D. Record what was tried and whether polling the path would catch it.
- If **E fails** (new path, not rediscovered, or no bytes after reopen), automatic reconnect is NO. Say whether Disconnect then Track timer recovers.
- A framing or baud the timer needs that the port refuses fails B for that timer.
- Failing B, C or F is NO overall. A crash or CPU spin during D or E is a NO.

**Record hardware settings separately:** the chip, working baud rates, refused rates, framing, and the timer's DTR behavior. The timer's real settings are found in M10.

## Historical: ORSSerialPort-era checklist (superseded, do not run)

Kept only to show what the spike once planned. The app no longer uses ORSSerialPort, and `availablePorts`, `ORSSerialPort(path:)` and the delegate callbacks named below do not exist in it. Use the checklist above.

Any USB-serial device will do: an adapter, an Arduino, a GPS puck, a label printer's serial mode, or the timer itself. Needs the Mac that will run the event, in case drivers differ.

1. Check out the branch with `spikes/m0-3a-serial/`. Add a mode to the spike that takes a path (or picks the first port) instead of creating a pty. This is not written yet.
2. Plug the device in with the app closed. Run `ls /dev/cu.*` before and after. Record the new name and what is plugged in (chip: FTDI, CH340, CP210x, PL2303 or other).
3. Does it appear in `availablePorts` (`ORSSerialPortManager`)? If the chip needs a driver and nothing appears, record that and which driver.
4. Open it with `ORSSerialPort(path:)` (the normal, public route). It must not return `nil`. This is the check the pty could not make.
5. Set 9600 baud, 8N1. Make the device send bytes (the timer, or loop TX to RX on an adapter). Do the bytes arrive in the log with rx and a timestamp? Try 19200, 38400, 57600 and 115200 and record which are accepted by the hardware.
6. Send bytes (`tx`) and confirm the device or a loopback sees them.
7. Close and reopen the port while the device stays plugged in. Does it still read?
8. **Unplug the cable while the port is open.** Record which of these fire and how long they take: `serialPortWasRemovedFromSystem`, `ORSSerialPortsWereDisconnected`, `didEncounterError` (with its code), `isOpen`. Does the app keep running without a crash or a CPU spin? Check Activity Monitor.
9. Plug the same device back in. Does `availablePorts` list it again? Does a fresh `open()` read bytes? Does the path name stay the same? Try a different USB port as well.
10. Plug in with the port closed, then unplug, then plug in again, to check the manager's notifications.
11. Optional: repeat with a USB hub in the middle and with two devices at once.
12. Write the results into this file under a new "M0.3b result" heading with a YES/NO verdict, using the gate below.

### M0.3b acceptance gate

**YES requires all of these, on real hardware:**

- **A. Enumeration and open by the public API.** The device appears in `availablePorts` and `ORSSerialPort(path:)` opens it (steps 3 and 4).
- **B. Bidirectional byte integrity.** rx and tx bytes match exactly, including non-text values such as `00 FF 7F 80 0D`, at one working baud (steps 5 and 6).
- **C. Close and reopen** with the device still attached (step 7).
- **D. Observable unplug.** Unplugging while open raises at least one signal the app can use (a removal callback, a failed `send`, or EIO/ENXIO in `didEncounterError`), with no crash and no sustained CPU spin (step 8).
- **E. Recovery.** After replug, the device is found again, opened with the public API, and bytes are read (step 9).

**Changes to the verdict:**

- If the unplug is **silent** (no callback, error or failed send, with `isOpen` still true), D fails and the verdict is **NO** for automatic disconnect handling. The app could not then show the disconnect on Race Control. Record exactly what was tried, and also whether polling `send` or the path's existence would detect it. 4.2 would then need that fallback before it can promise the 2 second retry.
- If **E fails** (not rediscovered, a new path, or reopen returns no bytes), the verdict is **NO** for automatic reconnect. Say whether an app restart, or closing and reopening the port, recovers. 4.2 would then ask the operator to press Reconnect.
- If A fails, the verdict is NO for ORSSerialPort with that device. Record the chip and any driver.
- Failing B or C is NO overall.
- A crash or a CPU spin during D or E is a NO even when the signals arrive.

**Hardware settings are recorded separately** from the verdict: the chip, the working baud rates, any rates refused, and the framing used. A rate the device refuses does not fail the gate unless no rate works. The timer's real settings are found in M10.

## Re-running the spike

```
cd spikes/m0-3a-serial
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run serial-spike
```

Exit status 0 means every check passed.
