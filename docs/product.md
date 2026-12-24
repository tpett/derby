# Product

One operator runs a derby from a Mac laptop. The audience watches a projector. The app builds the schedule, takes times from the track, ranks cars and shows results.

## Users

| User | Uses |
|---|---|
| Operator | Every management screen |
| Race Judge | Tells the operator how to rule. Has final authority, so the app never blocks an override. |
| Design judges | Fill in paper ballots |
| Audience | Public window, read-only |

Planning size is about 24 racers. The app must stay responsive at 100 entries and 400 heats.

## In scope

- Roster, check-in, weigh-in, car photos from any camera
- Lane-rotation schedules on 2, 3 or 4 lanes
- Official and Open classes
- Timer adapter with simulator, manual entry and one real driver
- Race control, corrections, one-off heats, run-offs
- Champion race
- Design award voting and results
- Seven public scenes, with an optional top N only limit on public standings
- Configurable title, troop line and logo
- Audit log and automatic backups, optionally to an external volume

## Out of scope

- Phone or web viewing, cloud hosting, accounts, more than one operator
- Online registration and payment
- Itemized build inspection
- Elimination brackets
- Undo (corrections and the audit log cover it)

## Race day

1. **Before.** Create the event. Set title, logo, levels and grouping. Enter racers and car numbers. Print the check-in sheet.
2. **Check-in.** Find the racer, photograph the car, record weight and pass/fail. A car that fails can move to the Open class.
3. **Build schedule.** Generate heats. Grouping and lane count lock after the first accepted heat. Racer and car edits stay open.
4. **Race.** Stage, arm, run, review, accept. Repeat. A setting combines stage and arm into one button (default off).
5. **Settle.** Run off any tie that affects an award.
6. **Champion race.** Build it when levels are settled. Unsettled levels need a confirm, never a block.
7. **Awards.** Show speed podiums per level and for Open class, design awards per effective award group (levels and body types as merged in Settings), then the champion podium.

Design votes can be entered at any point after check-in.

## Corrections

Any change applies at once, updates every standing, and reaches the public window within one second. It never interrupts a heat in progress.

| Action | Result |
|---|---|
| Edit a racer or car | Changes everywhere. A duplicate car number is refused. |
| Edit a time, outcome or lane | Works on any accepted heat, in place and audited. `accepted_at` is unchanged. |
| Discard a pending result | Returns the heat to Staged. Nothing was counted. |
| Re-run a heat before accept | Aborts the Armed or Running heat back to Staged. Unaccepted runs stay in the audit history and do not count. Only one heat may be Staged, Armed or Running. |
| Re-run a Done heat | Builds a new one-off heat with the same cars in the same lanes. It keeps the original stage and counts flag. Until its result is accepted, the old runs still count. |
| Re-run one car | Builds a new one-off heat with that car in the same lane, keeping stage and counts flag |
| Void a heat | Its runs stop counting. Restore is always allowed. It returns to Done, or to Queued if it has no accepted runs. A later replacement run keeps counting for its lane. |
| Delete or skip a Queued heat | Voids it, with no accepted runs. Restoring returns it to Queued. Use it for a mistaken one-off. |
| Swap lanes | Before a run, corrects the lineup. After a run, moves each time to the car that was really in that lane. A car left with two runs in one lane and none in another is flagged "needs make-up lane", and the app offers a counting one-off heat. The duplicate counts only for the lane it ran in. |
| Add a one-off heat | The operator picks a car per lane and whether it counts. It goes in as the next heat. |
| Withdraw or remove a car | Later heats show an empty lane. The car leaves the rankings. |
| Reinstate a withdrawn car | Its lanes fill again, because the heat keeps the entry |
| Change class or level after heats exist | Runs are kept. Votes for the car under its old group are ignored and flagged. The car gets make-up heats for lanes it still needs in its new group. |
| Late arrival | Counting make-up heats. Before the first accepted heat, build the schedule again. |

A car never has more than one counting run per lane: the latest accepted run in a non-voided counting heat. See [counting run](data-model.md#counting-run).

If a correction changes who should be in the champion race after it was built, warn the operator. Do not change the finalists automatically.

## Non-functional requirements

| Area | Requirement |
|---|---|
| Offline | Works with no internet. Fonts and assets are bundled. |
| Durability | Every change is committed immediately. Quitting mid-heat and reopening restores the heat, scene and settings. |
| Backup | After each accepted heat and every 5 minutes, write a consistent copy with the SQLite online backup API or `VACUUM INTO`. Never copy a live database folder. Photos are immutable: each is copied once into the backup destination and shared by every snapshot there, so recovery works without the original laptop. Retention keeps the newest 10 backups, then one per 15 minutes for backups up to 2 hours old, then one per hour for older ones; each bucket keeps its oldest backup, and the newest backup is never pruned. The 2-hour cutoff is a decision for the owner to confirm or change. A photo or logo that the event references but that exists neither in the event folder nor already in the backup destination fails the backup with an error naming the file and telling the operator to restore the file or remove its photo record; a file already copied to the destination keeps working after the original is gone. Backups to one destination run one at a time. The destination is configurable, so a backup can go to an external volume and survive a failed laptop. |
| Export | One `.derby` package holding the whole event (a consistent database snapshot plus the photos and logo it references), and a CSV of final results. Neither ever replaces an existing item. The CSV is UTF-8 with a byte-order mark (so Excel and Numbers read non-ASCII names) and CRLF records; strip the mark before feeding it to a strict RFC 4180 parser. Places include accepted run-offs. It has one row per ranked car with the event title in every row; a cell starting with `=`, `+`, `-`, `@`, tab or carriage return gets a leading apostrophe so a spreadsheet never runs it as a formula. |
| Speed | A timer result reaches the operator within 1 second. The public window updates within 1 second of accept. |
| Sleep | Display and system sleep are blocked while the public window is open |
| Legibility | Racer names and times at least 64 px on Now Racing and Heat Result at 1920×1080. A shrunk long name stays at 56 px or more. No audience label is below 24 px. Contrast at least 4.5:1, or 3:1 for text of 24 px and up. Placeholder labels in the mockups are exempt. |
| Color | Never the only signal. Lane numbers and places are always printed. |
| Controls | Every operator action works from the keyboard |
| Printing | Check-in sheet and judge ballots |
| Privacy | Children's names and photos stay on the laptop. Nothing is sent anywhere. The event folder defaults to Application Support, and the app warns if a synced location (iCloud Drive, Desktop, Documents) is chosen. |

Backup retention, for a 6-hour event starting on the hour with the last backup at 6:00 (bucket edges are on the clock: quarter hours, then whole hours; each bucket keeps its oldest backup):

| Backup cadence | Newest 10 | One per 15 min (4:00 to 5:59) | One per hour (before 4:00) | Kept |
|---|---|---|---|---|
| Every 5 minutes (73 backups) | 5:15 to 6:00 every 5 min | 4:00, 4:15, 4:30, 4:45, 5:00 | 0:00, 1:00, 2:00, 3:00 | 19 |
| Every minute (361 backups) | 5:51 to 6:00 every minute | 4:00, 4:15, 4:30, 4:45, 5:00, 5:15, 5:30, 5:45 | 0:00, 1:00, 2:00, 3:00 | 22 |
