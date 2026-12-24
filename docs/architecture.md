# Architecture

A native SwiftUI app for macOS 14 or later. No server and no network.

```mermaid
flowchart LR
    M[Management window] -- commands --> E[Race engine]
    T[Timer adapter] -- results --> E
    E -- transactions --> D[(Event folder)]
    E -- read-only state --> P[Public window]
    E -- state --> M
```

One engine owns all state. The management window sends it commands. The public window only observes.

## Modules

Use Swift packages so the logic builds and tests without the app.

| Module | Holds | Depends on |
|---|---|---|
| `DerbyCore` | Scheduling, scoring, ranking, ties, awards, heat state machine. Pure functions and value types. | Nothing |
| `DerbyStore` | GRDB records, migrations, audit writes, backups, import and export | `DerbyCore`, GRDB |
| `DerbyTimer` | `TimerAdapter`, simulator, serial driver, timer profiles and their parser | none: POSIX termios and `/dev/cu.*` |
| `DerbyEngine` | `RaceEngine`: command validation, transactions, published state and read-only snapshots. No views. | `DerbyCore`, `DerbyStore`, `DerbyTimer` |
| `DerbyApp` | Views, windows, camera, printing | All of the above |

`DerbyCore` must not import SwiftUI, AppKit or GRDB. It is where the risk is, so it gets the most tests. `DerbyEngine` is a separate package so a headless script can run a whole event through it from the command line.

**Why GRDB and not SwiftData:** every correction needs an explicit transaction that also writes an audit row, and standings are easier to express as queries over plain rows. **Why macOS 14:** it brings the Observation framework and the Continuity Camera device type.

## State

- `RaceEngine` is an `@Observable` class on the main actor. Commands are methods such as `accept(heat:)` and `rerun(heat:)`.
- Each command validates, writes one transaction, reloads the affected state, then publishes it. Each audit row carries the command name and a group id shared by the whole transaction.
- SQLite commands are small WAL transactions and run synchronously on the main actor. Blocking file or network work (reading and decoding a logo, for example) runs off the main actor before the transaction and is revalidated inside it. Backups never run on the engine's command path.
- Public views take a read-only snapshot and have no access to commands.
- Timer bytes arrive on a background task and reach the engine as an `AsyncStream` of events.

## Windows

| Window | Notes |
|---|---|
| Management | `WindowGroup` limited to one window. Laid out for 1440 wide. |
| Public | One `NSWindow` the app creates itself (`ProjectorHost`), not a SwiftUI scene. "Open Public Screen" in the Projector menu puts it on the chosen display as a borderless window sized to that `NSScreen`'s frame. |

- SwiftUI cannot place a window on a given display, so the app creates the `NSWindow` directly (a borderless window needs a subclass that can become key) and hosts the SwiftUI public view in it. This is the arrangement the M0.5a harness exercised; changing the style mask of a SwiftUI `Window` scene was never tested.
- Prefer the borderless window to native full screen. [INFERENCE] Native full screen depends on the "Displays have separate Spaces" setting and can blank the laptop display. Milestone 0 compares both and records the choice.
- Remember the display by its UUID, not its index.
- The race projector is an AirPlay display used as an extended display (Displays: Use as Separate Display). It appears as another `NSScreen`, so the window code is the same as for a cable. Research and the on-site checklist are in [the M0.5a spike](spikes/m0-5a-projector.md#airplay-extended-display).
- Watch `NSApplication.didChangeScreenParametersNotification` and `NSWorkspace.didWakeNotification`. If the projector disappears, hide the window at once (AppKit may already have moved it onto the laptop), keep racing, and warn on Race Control. Show or move the window only after the screen list has been quiet for one second, in case AirPlay posts bursts of notifications while it connects (unverified).
- A display that returns with a new UUID but the same name and size is offered to the operator in the warning ("Use ..."), never used silently.
- If mirroring is on, tell the operator to switch to an extended display.
- Lay the public view out at 1920×1080 and scale it to fit, with bars in the background color for other ratios.
- The projector panel and test pattern are in the Projector menu. A projector that is lost, never found, or mirrored hides the window and shows a warning on Race Control; racing is unaffected.
- Hide the pointer over the public window. Hold a `ProcessInfo` activity that blocks display and system sleep while it is open.

## Public scene sequencing

`PublicDisplayController` runs the scene sequence for the open event whether or not the public window is open, and stores the result with `setDisplayScene`. Operator picks go through its `pick(_:)`.

- The engine's `displayEvent` is a one-slot mailbox. The controller reads it after each main-actor turn, so events published in the same turn collapse to the newest one (accepting and staging in one turn shows Now Racing, not the result). A serial already applied is never applied again, and a controller starts after the engine's current serial, so opening an event does not replay an old event.
- Picking a podium with an unresolved tie, or a design awards group with undecided awards, asks first; Race Control shows the warning with Show Anyway and Cancel. The confirmation remembers the standings or awards it warned about: if they changed it asks again with the new warning, and any staging or accept event drops it.
- Photos are decoded off the main actor into at most 960 px images and become available when ready; scenes never read disk.
- On a podium, Space, Return and the right and down arrows reveal the next place (last place first); the left and up arrows hide them again. On design awards the same keys move between groups. Race Control passes these keys on when no time field has focus. Return goes to a focused time field first, then to a podium or design awards scene, and otherwise accepts the result.

## Car photos

The Roster has a "Take photo" button with a camera picker. Build it as in-app capture:

- `AVCaptureSession` with a live preview, cropped to 4:3. The picker lists any camera: the built-in one, USB cameras, and an iPhone through Continuity (`.continuityCamera`). The built-in and USB cameras need no shared Apple Account, so they are the fallback.
- Info.plist needs `NSCameraUsageDescription` and `NSCameraUseContinuityCameraDeviceType`.
- Continuity needs the iPhone and Mac on the same Apple Account, with Wi-Fi and Bluetooth on. Internet access is not needed. Test this at a venue-like location.

The simpler route is SwiftUI's `importableFromServices` with the "Import from iPhone" menu. Avoid it as the main path: developers report that showing a `Toggle` anywhere in the window disables those menu items (mjtsai.com, August 2024), and this app is full of toggles.

**Prove this in a throwaway app (milestone 0) before building the Roster screen.** If in-app capture fails, use a separate small window with no toggles for the menu route.

"Choose file instead" is always available, and so is dropping an image on the preview.

Save the original and a center-cropped 4:3 JPEG of 1200×900. Apply EXIF rotation first. Every screen uses the crop. Images larger than that are never loaded on the public window.

## Storage and backups

- The event folder defaults to Application Support. If the operator picks a synced location (iCloud Drive, Desktop or Documents), warn first: sync can corrupt SQLite and uploads children's names and photos.
- Never copy a live database folder. Back up with the SQLite online backup API or `VACUUM INTO`.
- Photos and other assets are immutable. Copy each one once into the backup destination and deduplicate snapshots within that destination, so recovery works with the source laptop unavailable.
- Retention is tiered: the last 10 backups, then one per 15 minutes for 12 hours (a race day), then one per hour.
- The backup destination is a setting (an external volume, for example), so the backups survive a failed laptop.
- The same code runs on a schedule and after each accepted heat. A backup opens as an event.

## Entitlements and distribution

The app runs on one known laptop. Build and run it from Xcode, or sign it for local use. If the sandbox is turned on, it needs the serial, camera and user-selected file entitlements.

## Tests

- `DerbyCore`: unit tests for every example in [race-rules.md](race-rules.md), plus property tests that any N from 1 to 100 gives each car each lane exactly once.
- `DerbyStore`: each command leaves an audit row, and a failure part-way leaves nothing. A backup opens as an event. Force-quit during a write loses nothing committed.
- `DerbyTimer`: replay recorded logs through each built-in profile, and test the profile matcher against hostile input (binary junk, huge lines, pathological templates) for bounded time and memory.

Snapshot tests of the public scenes are deferred (see [build-plan.md](build-plan.md#deferred)).
