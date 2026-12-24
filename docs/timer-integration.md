# Timer integration

The track and its timer are unknown until shortly before the event. It is expected to use a simple serial protocol over USB, but that is not confirmed. Everything else must work without it.

## Adapter

```swift
protocol TimerAdapter: Sendable {
    var events: AsyncStream<TimerEvent> { get }
    func connect() async throws
    func disconnect() async
    func arm(lanes: Set<Int>) async throws   // lanes that hold a car
    func reset() async throws
    func forceEnd() async throws             // no-op if unsupported
}

struct LaneResult: Sendable {
    let lane: Int                            // the timer's own lane or sensor number
    let time: Int?                           // microseconds; nil if the timer gave none
    let place: Int?                          // nil if the timer gave none
}

enum TimerEvent: Sendable {
    case connected(model: String?)
    case disconnected(reason: String?)
    case gateOpened                          // not all timers report this
    case result([LaneResult])
    case raw(direction: Direction, bytes: Data)
}
```

Only the driver knows the protocol. The engine maps each `LaneResult.lane` to a track lane, using the mapping in Timer & Display.

| Implementation | Purpose |
|---|---|
| Simulator | Times near 3 seconds with jitter. Settings for a missing lane, no result, a disconnect, and a fixed seed for tests. |
| Serial driver | The real track |

Manual entry is not an adapter. The operator can type times on Race Control at any point, with or without a timer.

## Behavior

- Staging and arming are separate steps. Arming calls `reset()`, then `arm(lanes:)`.
- Results arrive unprompted after the gate opens.
- The engine discards results that reach it before arming completes, but only those the adapter had already delivered when `reset()` and `arm(lanes:)` returned. A timer that resends its previous result later than that is indistinguishable from a real one: it becomes the pending result of the Armed heat, the operator sees it before accepting, and can re-run. Closing this needs an acknowledged arm in the real protocol.
- Results that arrive before the current heat is armed are discarded, so a late resend from the previous heat cannot land on the next one. They are logged and shown as a warning.
- A result for a heat that is not Armed or Running is logged and shown as a warning. It is never applied.
- A missing lane arrives blank for the operator to fill, mark DNF or re-run. A time in an empty lane is flagged.
- With no result 30 seconds after a `gateOpened` event, offer: keep waiting, enter by hand, or re-run. The timeout is adjustable and starts only on `gateOpened`. A timer that never reports the gate gets no automatic prompt; "Enter by hand" and "Re-run" are always available on Race Control.
- "Force end" on Race Control calls `forceEnd()` on a Running heat and is disabled if the driver does not support it.
- If a second result arrives before accept, keep the first and show a warning. Many timers resend.
- On disconnect, show it on Race Control and retry every 2 seconds. Do not change the heat.
- Some timers report place without time, or 0.000 or 9.999 for a missing lane. The driver turns those into a `LaneResult` with no time, and the place if given.
- Log every byte in both directions.

## Test run

Timer & Display has a "Test run" that arms the timer with no heat and shows the raw lane times as they arrive. Use it to confirm the sensor-to-lane mapping. Nothing is saved to any heat.

## Working out the protocol

1. Read the make and model from the timer. Look for a manual or published protocol.
2. Open the Timer Lab (Timer & Display). Pick the closest built-in profile, capture bytes, and watch which lines parse. Duplicate a profile and edit it until every line reads. [DerbyNet](https://github.com/jeffpiazza/derbynet) documents many timers; read its documentation for facts, but do not copy its code.
3. Plug it in and look for a new `/dev/cu.*` device. Some USB serial chips need a driver.
4. If there is no serial device, the timer may be HID or need its own software. Use manual entry for the event and revisit later.
5. Open the raw log. Try 9600 baud first, then 19200, 38400, 57600 and 115200. Garbled text means the wrong rate.
6. Record: power on, reset, a full heat, a heat with one lane empty, a heat where a car does not finish, and two heats in a row.
7. Save the logs as test fixtures and replay them in the Timer Lab.
8. Export the finished profile and add what you learned to this document.

For a timer that is not built in, follow docs/timer-reverse-engineering.md.

Set aside at least two hours with the track before the event. Two hours is the whole budget, so the common timers are built in as profiles written from their published manuals, and an unknown one is a profile edit, not a code change.

## Timer profiles

A timer is described by a `TimerProfile` (`Sources/DerbyTimer/Profiles`), a Codable, versioned value. The built-in timers and any custom one use the same shape and the same parser, so a new timer needs no code.

A profile holds:

- **Serial settings:** baud rate, data bits, parity, stop bits. The driver (`derby-4v7.6`) must apply all four; the link seam passes only the baud rate today.
- **Framing:** lines ending in any of several terminators (`\r`, `\n`, `\r\n`), fixed-length records, or bytes between a start and an end marker. A frame over 4096 bytes is dropped, so memory is bounded.
- **Rules,** tried in order on each frame: `result` (one line holds every lane), `resultPart` and `resultEnd` (one line per lane, then an end line), `gate`, `model` (the rest of the line names the timer) and `ignore`. A rule matches by the text a line starts with, or equals.
- **Result template:** a small language, not a regular expression. `{lane}`, `{time}`, `{place}`, `{place?}`, `{ws}`, `{ws?}`, `{word}`, `{word?}` and `{link}` (an `=` or spaces) plus literal text. The matcher reads left to right and never backtracks, so cost is linear in the line length. Templates are capped at 200 characters and 32 parts, and a line at 64 results.
- **Units and lanes:** seconds, milliseconds, 0.1 ms or microseconds, converted with integer arithmetic; a "no time" limit (default 9.999 s) alongside the existing 0.000 rule; lane labels as numbers or letters; a lane map (reverse, offset).
- **Commands,** with `\r \n \t \0 \\ \xHH` escapes: reset, force end, one sent when the port opens, and arm. Arm clears lane masks, masks every lane without a car (`{lane}`, `{letter}` or `{lowerLetter}` fill in the timer's own lane), then sends a final command such as "send results".
- **Identification:** a profile can say the timer answers its open command with a name that a `model` rule reads.

`ProfileTimerParser` implements the existing `TimerParser`, and `SerialTimerAdapter(link:profile:)` opens the link at the profile's baud rate. The simulator, race loop and corrections do not change.

### Where profiles live

- **Library:** one `<id>.json` per custom profile in `~/Library/Application Support/Derby/TimerProfiles`, shared by every event on this Mac. Files are plain, sorted-key JSON, so they can be emailed, edited in a text editor and imported again. Built-in ids are reserved.
- **Event:** choosing "Use for this event" copies the whole profile into the event's `timer_settings` JSON (`TimerSettings.profile`). The event stays self-contained after a backup, restore or move to another laptop, and the change is audited with the other timer settings. No migration was needed because the column already holds JSON.

The file carries `version` (now 1). A newer file is refused with a message rather than half read.

### Timer Lab

Timer & Display has a "Timer profile" card with "Open Timer Lab" (Shift-Command-L). The Lab:

- takes bytes from a live capture (the same link seam the adapter uses), a pasted hex or escaped-text dump, or a saved timer log or raw file;
- shows them as hex and text;
- runs them through the chosen profile and shows the lane times, a line-by-line outcome, and for the first failing line its column and what was expected, with a caret under it;
- edits custom profiles with a message under every field that fails validation;
- duplicates, saves, deletes, imports and exports profiles, and stores the choice in the event.

Live capture is disabled, with the reason shown, until the production serial link (`derby-4v7.6`) exists, and while a timer is attached.

### Sources and what is verified

Every parser was written from published documentation only. No code from DerbyNet or any other project was read or copied; DerbyNet's documentation was used for the list of timer families. Each row says what a source states. A detail with no published source is UNVERIFIED and is covered only by a synthetic fixture under `Tests/DerbyTimerTests/Fixtures/synthetic/`, which shows the parser follows the profile and proves nothing about the hardware.

| Timer | Profile | Source | Verified | UNVERIFIED |
|---|---|---|---|---|
| Micro Wizard Fast Track K1, K2, K3, Q-series | `fast-track` | [Micro Wizard K2 Grand Prix instructions](https://thirdottawa.com/wp-content/uploads/finish_line_k2_grand_prix_instructions.pdf), [K1 instructions](https://cdn.shopify.com/s/files/1/0788/7562/3729/files/K1_instructions_with_RS.pdf?v=1703017627) | Result line `A=3.001! B=3.002" ...` (lane letter, `=`, seconds with 3 decimals, place character `!` `"` `#` `$` `%`); CR LF (N1) or LF CR (N0) ending; commands `MA`-`MG` mask lanes and `MG` clears them; `RA` forces the end; the timer sends results when every unmasked lane finishes | Baud rate and parity (9600 8N1 assumed, as GrandPrix Race Manager's [custom-timer page](https://grandprix-software-central.com/index.php/faqs/gprm/hardware) calls it "common"); the response to `RV`; the `N2` 5-digit format; whether unfinished lanes read 9.999 (fixture assumes so); mask count (6 assumed). Fixture `fast-track-k-series.log` is synthetic |
| BestTrack Champ and eTekGadget SmartLine (native lower-case commands) | `champ-smartline` | [Champ Timer command manual](http://besttrack.com/Champ%20Timer%20Command%20Manual.pdf) (also [on ManualsLib](https://www.manualslib.com/manual/814109/Besttrack-Champ-Timer.html)), [SmartLine race management page](https://etekgadg.ipower.com/RaceManagement.htm) | Commands end in CR; `r` resets, `rg` returns results when the race ends, `ra` forces the end, `om0` and `om<n>` mask lanes, `od` sets 3 to 5 decimals, `ol` and `op` set lane and place characters; result line `A=0.851c B=0.497b ...` ending CR LF; masked or unfinished lanes read 9.999 or 9.9999 with a space for the place; `?` answers a bad command; SmartLine's lower-case commands run at 9600 baud | Champ's own baud rate (the Champ manual page that gives it is an image); the default `ol`/`op` characters (the profile accepts letters or digits and lets the place be letters or symbols, not digits); whether `rg` must be re-sent every heat (the profile sends it on every arm). Fixture `champ-smartline.log` is synthetic, built from the manual's own examples |
| Champ and SmartLine in DTX000 mode, and DerbyMaster-style output | `dtx000` | Champ command manual (`ox1`, DTX000 description), [SmartLine FAQ](https://etekgadget.com/faq.htm) (the `dd` display) | Result line `1 1.1234 2 2.2345 3 3.3456` in finishing order; a space resets; sent when the last car finishes | The serial parameters in DTX mode (the manual lists them in an image; 9600 8N1 assumed); that DerbyMaster itself sends nothing else. Fixture `dtx000.log` is synthetic |
| PDT Arduino timer | `pdt` | [PDT software page](http://dfgtec.com/pdt-software), the author's GrandPrix custom-timer settings | 9600 8N1; `R` resets and replies `K`; `G` checks the gate; `B` announces the start; `M<lane>` masks and `U` clears; `F` forces the end; times to 0.0001 s with a maximum of 9.9999; lane labels are numbers | The result line layout and line endings (`lane=time` or `lane time` pairs per GrandPrix's [data specification](https://grandprix-software-central.com/index.php/faqs/gprm/hardware) assumed); whether `B` and `K` end with a line break. Fixture `pdt.log` is synthetic |
| Generic lane/time lines (any "custom serial timer") | duplicate `dtx000` | GrandPrix Race Manager [custom-timer data specification](https://grandprix-software-central.com/index.php/faqs/gprm/hardware) | Lane number first; `=` or spaces between lane and time; spaces or CR LF between pairs; 9.9999 or 0.0000 for no time; verbose multi-line output is handled by `resultPart` and `resultEnd` rules (a test covers the specification's own example) | Nothing: this describes the format, not a device |
| Cook's Projects Race Timer and Speedometer | none | [Datalink instructions](https://www.cooksprojects.com/datalink-instructions) | 57600 baud, 8N1, xon/xoff | The output layout is only shown as a screenshot, so there is no profile. Capture it in the Timer Lab |
| DerbyDog, NewBold, RaceMaster, The Judge, Derby Magic, SuperTimer, Derby Timer, Bert Drake | none | Named as supported by [GrandPrix](http://grandprix-software-central.com/index.php?Itemid=33&catid=20&id=53&view=article) and [DerbyNet](https://derbynet.org/builds/docs/Timer%20Operation.pdf) | Their existence | No published protocol was found; use the Timer Lab |

### Superseded work

This replaces bead `derby-4v7.4` ("Parsers for common timers, written ahead"): the parsers now ship as profiles, the licence question is settled by writing from manuals only, and custom timers no longer need a code change. The serial driver (`derby-4v7.6`) is still separate.
