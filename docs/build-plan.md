# Build plan

Work in order. The track comes last because nobody has it yet.

| # | Milestone | Done when |
|---|---|---|
| 0 | **Prove the unknowns** in throwaway code: iPhone capture, full-screen window on a second display, serial read from any USB device | Each has a written yes or no |
| 1 | **`DerbyCore`** | Every table and example in [race-rules.md](race-rules.md) passes as a test. For 1 to 100 cars on 2, 3 and 4 lanes, each car gets each lane exactly once. |
| 2 | **Storage and Event Settings** | Create, close and reopen an event. Title and logo changes show everywhere. Each change leaves an audit row. |
| 3 | **Roster** | Add, edit, weigh, inspect, photograph and withdraw. Duplicate numbers refused. 5.009 oz passes and 5.01 does not. Check-in sheet prints. |
| 4 | **Schedule and Race Control, manual times** | A full event runs by typing times: both groupings, re-runs, voids, one-off heats, jumped rails, removals, run-offs. |
| 5 | **Public window** | All seven scenes follow live state on a second display. Unplugging and reconnecting the display recovers. |
| 6 | **Timer adapter and simulator** | Simulated heats run start to finish, including a missing lane, no result, a duplicate result and a disconnect. |
| 7 | **Champion race and Open class** | Finalists are picked correctly, including after a run-off. Open cars never appear in official results. |
| 8 | **Design judging** | Votes, ties and Race Judge rulings work. Ballots print. Awards show on the projector. |
| 9 | **Backups, export, audit view** | Force-quit in each heat state and reopen with nothing lost. A backup opens as an event. |
| 10 | **Real timer** | Four lane times arrive from the actual track and map to the right lanes. Logs are saved as fixtures. |
| 11 | **Rehearsal** | 24 cars, real projector, real track, with deliberate mistakes and corrections |

The event can run on milestones 1 to 5 alone, with typed times. If time is short, protect those first.

## Risks

| Risk | Response |
|---|---|
| The timer is not serial, or its protocol cannot be worked out | Typed times always work |
| iPhone capture is unreliable | File picker, drag and drop, or a separate capture window |
| AirPlay lags or drops | Wired connection. Bring the adapter and a spare cable. |
| The laptop fails | Copy the latest backup to a second Mac with the app installed. Test this at rehearsal. |
| First SwiftUI project for the owner | Logic lives in `DerbyCore`, testable from the command line |
