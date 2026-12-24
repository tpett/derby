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

On a pty, ORSSerialPort's 10 ms modem-line poll fails with `ENOTTY` (25) and sends `didEncounterError` every time, roughly 100 a second. A real USB serial port does not do this. The spike logs each distinct code once.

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

- **4.3 (serial transport):** put the port behind a small protocol so tests inject bytes without ORSSerialPort or a pty. The pty path needs private API.
- **Disconnect handling in the adapter:** treat any of these as a disconnect: `serialPortWasRemovedFromSystem`, `ORSSerialPortsWereDisconnected` from the manager (not exercised here), a failed `send`, or a `didEncounterError` with EIO or ENXIO. Do not rely on one signal. `ENOTTY` is not a disconnect on a pty, but a real device should never produce it.
- **Reconnect:** `close()` then `open()` on the same port object works. After a real unplug the port object may be gone from the system, so reconnect should look the path up again in `availablePorts`.

## Checklist for the owner: M0.3b (real USB serial device)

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
12. Write the results into this file under a new "M0.3b result" heading with a YES/NO verdict.

## Re-running the spike

```
cd spikes/m0-3a-serial
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run serial-spike
```

Exit status 0 means every check passed.
