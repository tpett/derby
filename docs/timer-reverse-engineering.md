# Unknown timer runbook

For an agent (or person) who has the track's timer, a Mac and about two hours, and the timer is not a built-in profile. The goal is one exported profile file that reads every lane time correctly, plus recordings that prove it.

Read `docs/timer-integration.md` first: it defines the profile fields, the template tokens and the Timer Lab. `Sources/DerbyTimer/Profiles/BuiltInTimerProfiles.swift` holds four worked examples. Do not copy code from DerbyNet or any other project; read published manuals and docs for facts only.

## Rules

- Never invent a protocol detail. Every claim in the final profile is either observed in a recording or labelled UNVERIFIED in its `notes`.
- A profile must never produce a wrong time silently. Write result templates strictly enough that a damaged line matches no rule: an unmatched line yields no result, and the race loop then offers "Enter by hand" when no result arrives. Do not loosen a template to make a doubtful line parse.
- Work from recordings, not live trial and error. Each hypothesis is tested by replaying a saved log in the Timer Lab, so it can be repeated.
- Keep every raw recording. They become fixtures under `Tests/DerbyTimerTests/Fixtures/` if time allows.

## 1. Identify the timer (10 minutes)

1. Photograph the label and the ports: make, model, firmware, USB, DB9 or RJ-style.
2. Search for a manual or protocol sheet by model. Published command lists and sample result lines are the best evidence. Note each URL.
3. Check whether it matches a built-in (`fast-track`, `champ-smartline`, `dtx000`, `pdt`). Many timers emulate one of these. Start with the closest built-in even if unsure.

## 2. Connect and find the device (5 minutes)

1. Plug in USB. Run `ls /dev/cu.*` before and after; the new entry is the timer (for example `/dev/cu.usbserial-XXXX`).
2. No new device: the chip may need a vendor driver (FTDI, CH340 and Prolific are common), or the timer is HID or Bluetooth. Check System Information > USB. If it cannot appear as a serial port, stop and tell the owner; typed times on Race Control ("Enter by hand") are the fallback.

## 3. Record raw bytes (30 minutes)

Until the production serial link (bead `derby-4v7.6`) exists, the Timer Lab's live capture is disabled. Capture from a terminal and open the file in the Timer Lab ("open a saved log" or paste hex).

```sh
DEV=/dev/cu.usbserial-XXXX
BAUD=9600
stty -f "$DEV" "$BAUD" cs8 -parenb -cstopb raw -echo
cat "$DEV" | tee capture-$BAUD.bin | xxd -g1 -c16
```

If the Lab's live capture works when you read this, use it instead and save the log.

- Try 9600 first, then 19200, 38400, 57600 and 115200. Readable text or a repeating pattern means the right rate. Random high-bit bytes mean the wrong rate or parity; also try `parenb` (even parity) and 7 data bits (`cs7`).
- Some timers send nothing until asked. Try a bare carriage return, the manual's reset or version command, then the manual's "send results" command. Write each command and each reply into a notes file with timestamps.
- Record these scenarios, one file each, noting what you physically did:
  1. Power on, idle for 30 seconds.
  2. Reset, then a full heat with all lanes finishing (note which car or lane finished in what order).
  3. A heat with one lane empty.
  4. A heat where one car does not finish.
  5. Two heats in a row without touching the computer.
  6. A heat with a deliberate tie, if the timer can show one.
  7. Reverse lane order: trip lane 1 only, then lane 2 only, and so on, to learn which sensor is which lane.

## 4. Read the stream (20 minutes)

For each recording decide:

- **Framing:** what ends a record (CR, LF, CR LF, LF CR, a fixed length, or start and end markers)?
- **Result shape:** one line with every lane, or one line per lane followed by an end line?
- **Lane label:** number or letter, and is it 1-based?
- **Time:** units (seconds, milliseconds, 0.1 ms, microseconds), the number of decimals, and the "did not finish" sentinel (often `0.000`, `9.999` or spaces).
- **Place marker:** a trailing character, a rank column, or none.
- **Noise:** acknowledgements, echoes, version banners, heartbeat lines that must be ignored.
- **Gate or ready signals:** lines that say the gate opened or the timer is ready.

Cross-check at least two heats by hand against the physical finish order. Do not proceed if the times do not match what you saw.

## 5. Build the profile (30 minutes)

1. In the Timer Lab, duplicate the closest built-in. Rename it and give it a stable id (lowercase, hyphens).
2. Set serial settings (baud, data bits, parity, stop bits) from step 3.
3. Set framing from step 4.
4. Add one rule per kind of line, in the order they should be tried: `ignore` rules for noise first, then the `result` (or `resultPart` plus `resultEnd`) rule with an entry template such as `{lane}={time}{place?}`. The tokens are `{lane}`, `{time}`, `{place}`, `{place?}`, `{ws}`, `{ws?}`, `{word}`, `{word?}` and `{link}`.
5. Set the time unit, the no-time limit and the lane map (reverse, offset) from steps 4 and 3.7.
6. Fill in commands only for ones the manual or a recording proves: reset, force end, the connect command, and the arm sequence (clear masks, mask lanes without cars, then "send results"). Leave a command empty rather than guess it.
7. Put sources and every unverified assumption in `notes`.
8. Fix every validation message under the fields before testing.

## 6. Prove it (20 minutes)

- Replay every recording from step 3 in the Timer Lab. The expected outcome: scenarios 2, 5 and 7 give the correct lane times in the correct lanes; scenario 3 gives no time for the empty lane; scenario 4 gives no result for the car that did not finish and never a made-up number; noise lines are ignored, not reported as failures.
- Corrupt a copy of a recording (delete a byte, cut a line short). Success is: no result for that heat and never a wrong time. The Lab will usually mark the line "No rule matches this line" (not matched); a column and caret appear only when a rule matches and the template then fails. Either outcome passes. Any result row built from a damaged line fails the test: tighten the template.
- Compare against the physical order from your notes, time for time.
- Select the profile for the event ("Use for this event") and run the app's Test run on the timer with the real lanes once the serial link exists. Confirm lane mapping with one car per lane.

## 7. Deliver

1. Export the profile JSON (Timer Lab > Export). Name it after the timer, for example `acme-timer-3000.json`.
2. Save recordings and your notes file next to it, for example `docs/timer-captures/<timer>/`. Contain no private data.
3. Add a row to the evidence table in `docs/timer-integration.md`: timer, source URL or "observed", verified details, UNVERIFIED details.
4. If a field the timer needs is missing from the profile format (for example a framing or template feature), do not hack around it. Write down the smallest change, mark the timer as needing it, and tell the owner; use typed times on Race Control ("Enter by hand") for the event if there is no time to build it.

## When to stop

If after the allotted time a full heat does not parse correctly and repeatably, stop, tell the owner, and run the event with typed times on Race Control ("Enter by hand", see `docs/screens.md`). Time spent guessing is worse than a clean fallback.
