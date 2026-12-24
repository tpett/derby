# Build plan

Work in order. The track comes last because nobody has it yet. The timer adapter and its simulator come before Race Control, so heats can be armed and run without typing four times.

The event date, the feature-freeze date and the laptop's macOS version are unresolved prerequisites. Confirm them before milestone 0 starts (see [decisions.md](decisions.md#still-needed-from-the-owner)). Dates:

| Date | Value |
|---|---|
| Event | _not yet known_ |
| Feature freeze | _not yet known_ |
| Go / no-go on the app (see Risks) | _not yet decided_ |

| # | Milestone | Done when |
|---|---|---|
| 0 | **Prove the unknowns** in throwaway code: camera capture (built-in, USB, Continuity), a borderless window sized to the `NSScreen` of a second display versus native full screen, serial read from any USB device, Open Sans at 75% width through the variable `wdth` axis (Core Text), multi-page printing | Each has a written yes or no. For the projector window, both approaches are compared and one is chosen. |
| 1 | **`DerbyCore`**, including Open class rules | Every table and example in [race-rules.md](race-rules.md) passes as a test. For 1 to 100 cars on 2, 3 and 4 lanes, each car gets each lane exactly once. Open cars are excluded from official results. |
| 2 | **Storage, Event Settings and backups** | Create, close and reopen an event. Title and logo changes show everywhere. Each change leaves an audit row. Backups run (SQLite online backup or `VACUUM INTO`, tiered retention, configurable destination) and a backup opens as an event. Force-quit mid-write and reopen loses nothing committed. |
| 3 | **Roster** | Add, edit, weigh, inspect, photograph and withdraw. Move a car to Open. Duplicate numbers refused. 5.009 oz passes and 5.01 does not. Check-in sheet prints. |
| 4 | **Timer adapter and simulator**, with the Timer & Display screen | Simulated heats run start to finish through the adapter, including a missing lane, no result, a duplicate result, a result before arming, a timer with no gate event and a disconnect. Test run shows raw lane times with no heat. |
| 5 | **Schedule and Race Control** | A full event runs on the simulator and by typing times: both groupings, Open class, re-runs, voids, one-off heats, make-up heats, jumped rails, removals, run-offs. Force-quit in each heat state and reopen: Armed and Running return as Staged and every accepted run is intact. |
| 6 | **Public window** | All seven scenes follow live state on a second display. Unplugging and reconnecting the display recovers. |
| 7 | **Champion race** | Finalists are picked correctly, including after a run-off. With unsettled levels the build asks for confirmation instead of blocking. |
| 8 | **Design judging** | Votes, direct winner entry, ties and Race Judge rulings work. Ballots print. Awards show on the projector. |
| 9 | **CSV export and audit view** | Export opens in a spreadsheet. Audit view lists transactions by group. |
| 10 | **Real timer** | Four lane times arrive from the actual track and map to the right lanes. Logs are saved as fixtures. |
| 11 | **Rehearsal** | 24 cars, real projector, real track, with deliberate mistakes and corrections. The kit and script are in [rehearsal.md](rehearsal.md) |

The event can run on milestones 1 to 6 alone (core, storage, roster, adapter with simulator, schedule and Race Control, public window), with typed times. If time is short, protect those first.

## Risks

| Risk | Response |
|---|---|
| The app is not ready in time | Run the event on paper or on DerbyNet. Decide by the go / no-go date above, set a few weeks before the event. |
| The timer is not serial, or its protocol cannot be worked out | Typed times always work |
| Camera capture is unreliable | Pick another camera, use the file picker, drag and drop, or a separate capture window |
| AirPlay lags or drops | Wired connection. Bring the adapter and a spare cable. |
| The laptop fails | Backups go to a configurable destination such as an external volume. Open the latest on a second Mac with the app installed. Test this at rehearsal with the [restore drill](restore-drill.md). |
| A lane or sensor dies mid-event | Sensor failure only: enter that lane's time by hand (stopwatch or finish judge) and continue. Physical lane damage: pause racing and repair. The lane count stays locked, and no car is left without a run in a lane. |
| First SwiftUI project for the owner | Logic lives in `DerbyCore`, testable from the command line |

## Deferred

Not in version 1. Revisit after the event.

- VoiceOver labels on every action
- Snapshot tests for each public scene
- Management window layouts below 1440 wide: stacking panels, sortable columns, drag to reorder heats
- SVG and PDF logos, and a second logo for light backgrounds
