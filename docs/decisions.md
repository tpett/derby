# Decisions

**Owner** means Travis decided it. **Rules** means it comes from the 2026–2027 National Worthy Derby Standards for Troops (document 26-27NWD-Troop-1.0). **Accepted** means the spec author proposed it and Travis approved it on 2026-12-23.

## Settled

| # | Decision | Source |
|---|---|---|
| 1 | Native SwiftUI app for macOS. One app, two windows. | Owner |
| 2 | The public display is a separate borderless window filling an extended display (wired or AirPlay). The laptop keeps the management window. | Owner |
| 3 | The projector is the only audience display. No phone or web viewing. | Owner |
| 4 | Tournament software is built first. The track and timer are unknown until shortly before the event, so the timer sits behind an adapter. | Owner |
| 5 | Main title and logo are configurable in Event Settings. | Owner |
| 6 | Default title is "Worthy Derby". Default troop line is "Troop TX-2456". | Owner |
| 7 | The organizer picks heat grouping per event: each level separately, or levels mixed and ranked by level. | Owner |
| 8 | Version 1 includes design award judging, an Open class, and a champion race. | Owner |
| 9 | Inspection is a recorded weight plus one pass/fail. There is no itemized checklist. | Owner |
| 10 | Car numbers are assigned before race day so boys can paint them on. The number is entered at registration. | Owner |
| 11 | Car photos are taken at registration with any camera (built-in, USB, or an iPhone through Continuity), with a file fallback. | Owner |
| 12 | Photos appear beside names wherever there is room, always at a consistent aspect ratio. | Owner |
| 13 | Everything can be corrected at any time: times, names, car details, re-runs, one-off heats. | Owner |
| 14 | The mockups use invented names. Real names stay out of the repository. | Owner |
| 15 | Racing categories are the five program levels: Foxes, Hawks, Mountain Lions, Navigators, Adventurers. | Rules (suggested) |
| 16 | Each car races once in every lane. Drop the slowest time and average the rest. | Rules (suggested) |
| 17 | Ties are broken by a single run-off race. | Rules (suggested) |
| 18 | First jumped rail: re-run the heat. Second: the car is removed. | Rules (suggested) |
| 19 | Weight limit is 5.00 oz. Digits past two decimals are truncated, not rounded. | Rules (required) |
| 20 | Speed awards go to the top three in each level. | Rules (suggested) |
| 21 | Eight design awards per level: four for Wood Block, four for 3D-Printed/CNC. At least three judges. The Race Judge breaks ties and may decide any award left undecided. | Rules (suggested) |

The national document marks car-build rules as required and race-format rules as suggested. That is why the format rules are settings and not constants.

## Accepted defaults

The rules leave these open. All are approved; build them as written.

| # | Decision | Why |
|---|---|---|
| D1 | Heat grouping starts as "Mix levels, rank by level". | Fills all four lanes when a level has few cars. |
| D2 | One finalist per level in the champion race, adjustable 1 to 3. | Five finalists make a quick five-heat final. |
| D3 | Champion race times start fresh and use the same scoring. | A fresh final is easier to follow and starts every finalist even. |
| D4 | One unfinished run counts as the dropped run. Two or more make the car incomplete, ranked below every complete car. | The rules do not cover this. |
| D5 | Judging is one vote per judge per award. Most votes wins. The operator enters paper ballots. | The rules require a panel but give no method. |
| D6 | A car may win several design awards. | The rules do not forbid it. |
| D7 | The Open class has its own schedule, standings and podium. It is not in design awards or the champion race. | Keeps official results clean. |
| D8 | Runs of withdrawn and removed cars stay in history but are not ranked. | |
| D9 | Averages are compared after rounding to 4 decimals. Equal at that precision is a tie. | What the audience sees decides ties. |
| D10 | SQLite through GRDB, serial through POSIX termios on `/dev/cu.*` (ORSSerialPort cannot open a pty, so it could not be tested without hardware), macOS 14 minimum. | See [architecture.md](architecture.md). |
| D11 | The one-minute repair limit for a disabled car is timed by an official, not the app. | |
| D12 | One round only. Each car races once in every lane. | Multi-round scoring was undefined; it is not in version 1. |
| D13 | Grouping and lane count lock after the first accepted heat. Late arrivals get counting make-up heats. | Mid-race regeneration is the hardest algorithm and has no acceptance test. |
| D14 | Staging and arming are separate. "Stage and arm in one step" is a setting, off by default. | Cars are still being placed after staging. |
| D15 | The event folder defaults to Application Support. Backups go to a configurable destination with tiered retention. Each immutable photo is copied once there and shared by snapshots. | Synced folders can corrupt SQLite and expose photos; a failed laptop must be survivable, so a backup must not depend on the laptop's disk. |
| D16 | The Race Judge is never blocked: the champion race can be built with unsettled levels, after confirmation. | The operator can always override. |

## Still needed from the owner

The event date, the feature-freeze date and the laptop's macOS version are unresolved prerequisites. Confirm them before milestone 0 starts. Milestone 10 needs the timer. Nothing else blocks milestones 1 to 6.

- Event date.
- Feature-freeze date.
- Race-day laptop macOS version (must be 14 or later; D10 depends on it).
- Timer make and model, as soon as anyone knows it.
- The Trail Life USA logo file, white or outlined version.
- Check-in, racing and awards times.
- Any troop or area height limit below the national 6 inches. The app does not check it.

## Rejected

| Idea | Reason |
|---|---|
| Ruby web app with two browser windows | Owner chose SwiftUI |
| "Trail Life Grand Prix" as the default title | The national rules call the event the Worthy Derby |
| Elimination bracket | Conflicts with one run in every lane |
| Itemized inspection checklist | Left out of version 1 by the owner |
| Best single run as the tie-breaker | The rules call for a run-off |
| Multiple rounds | Removed from version 1; one round only |
| Mid-race schedule regeneration with partial runs | Removed from version 1; use make-up heats |
