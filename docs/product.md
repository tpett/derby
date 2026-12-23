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

- Roster, check-in, weigh-in, car photos
- Lane-rotation schedules on 2, 3 or 4 lanes
- Official and Open classes
- Timer adapter with simulator, manual entry and one real driver
- Race control, corrections, one-off heats, run-offs
- Champion race
- Design award voting and results
- Seven public scenes
- Configurable title, troop line and logo
- Audit log and automatic local backups

## Out of scope

- Phone or web viewing, cloud hosting, accounts, more than one operator
- Online registration and payment
- Itemized build inspection
- Elimination brackets
- Undo (corrections and the audit log cover it)

## Race day

1. **Before.** Create the event. Set title, logo, levels and grouping. Enter racers and car numbers. Print the check-in sheet.
2. **Check-in.** Find the racer, photograph the car, record weight and pass/fail. A car that fails can move to the Open class.
3. **Build.** Lock the roster and generate heats. Locking does not prevent later edits.
4. **Race.** Stage, arm, run, review, accept. Repeat.
5. **Settle.** Run off any tie that affects an award.
6. **Champion race.** Build it once every level is settled.
7. **Awards.** Show a podium and design awards for each level, then the champion podium.

Design votes can be entered at any point after check-in.

## Corrections

Any change applies at once, updates every standing, and reaches the public window within one second. It never interrupts a heat in progress.

| Action | Result |
|---|---|
| Edit a racer or car | Changes everywhere. A duplicate car number is refused. |
| Edit a time or outcome | Works on any accepted heat |
| Re-run a heat | Returns the lineup to Staged. When the new result is accepted, the old runs are superseded, not deleted. Until then the old runs still count. |
| Re-run one car | Runs it alone in the chosen lane. Replaces that car's run for that lane. |
| Void a heat | Its runs stop counting. It can be restored. |
| Swap lanes | Before a run, corrects the lineup. After a run, moves each time to the car that was really in that lane. |
| Add a one-off heat | The operator picks a car per lane and whether it counts. It goes in as the next heat. |
| Withdraw or remove a car | Later heats show an empty lane. The car leaves the rankings. |
| Late arrival | Regenerate the heats that have not run, or use counting one-off heats |

A counting one-off run replaces the car's run in the same lane if one exists. A car never has more than one counting run per lane per round.

If a correction changes who should be in the champion race after it was built, warn the operator. Do not change the finalists automatically.

## Non-functional requirements

| Area | Requirement |
|---|---|
| Offline | Works with no internet. Fonts and assets are bundled. |
| Durability | Every change is committed immediately. Quitting mid-heat and reopening restores the heat, scene and settings. |
| Backup | Copy the event after each accepted heat and every 5 minutes. Keep the last 20. |
| Export | One file holding the whole event, and a CSV of final results |
| Speed | A timer result reaches the operator within 1 second. The public window updates within 1 second of accept. |
| Sleep | Display and system sleep are blocked while the public window is open |
| Legibility | Racer names and times at least 64 px on Now Racing and Heat Result at 1920×1080, and no audience text below 24 px. Contrast at least 4.5:1, or 3:1 for text of 24 px and up. Placeholder labels in the mockups are exempt. |
| Color | Never the only signal. Lane numbers and places are always printed. |
| Controls | Every operator action works from the keyboard and has a VoiceOver label |
| Printing | Check-in sheet and judge ballots |
| Privacy | Children's names and photos stay on the laptop. Nothing is sent anywhere. |
