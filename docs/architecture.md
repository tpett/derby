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
| `DerbyTimer` | `TimerAdapter`, simulator, serial driver, parser | ORSSerialPort |
| `DerbyApp` | Views, windows, engine, camera, printing | All of the above |

`DerbyCore` must not import SwiftUI, AppKit or GRDB. It is where the risk is, so it gets the most tests.

**Why GRDB and not SwiftData:** every correction needs an explicit transaction that also writes an audit row, and standings are easier to express as queries over plain rows. **Why macOS 14:** it brings the Observation framework and the Continuity Camera device type.

## State

- `RaceEngine` is an `@Observable` class on the main actor. Commands are methods such as `accept(heat:)` and `rerun(heat:)`.
- Each command validates, writes one transaction, reloads the affected state, then publishes it.
- Public views take a read-only snapshot and have no access to commands.
- Timer bytes arrive on a background task and reach the engine as an `AsyncStream` of events.

## Windows

| Window | Notes |
|---|---|
| Management | `WindowGroup` limited to one window. Usable down to 1024 wide. |
| Public | A single `Window`. "Open public screen" moves it to the chosen display and makes it full screen. |

- SwiftUI cannot place a window on a given display. Reach the `NSWindow` through an `NSViewRepresentable` and set its frame from the chosen `NSScreen`.
- Remember the display by its UUID, not its index.
- An AirPlay display used as a separate display appears as another `NSScreen`, so it needs no special code. Prefer HDMI or USB-C for the event; AirPlay adds delay and depends on the venue network.
- Watch `NSApplication.didChangeScreenParametersNotification`. If the projector disappears, keep racing, warn on Race Control, and put the window back when the display returns.
- If mirroring is on, tell the operator to switch to an extended display.
- Lay the public view out at 1920×1080 and scale it to fit, with bars in the background color for other ratios.
- Hide the pointer over the public window. Hold a `ProcessInfo` activity that blocks display and system sleep while it is open.

## Car photos

The Roster has a "Take photo with iPhone" button. Build it as in-app capture:

- `AVCaptureSession` with the `.continuityCamera` device type and a live preview, cropped to 4:3.
- Info.plist needs `NSCameraUsageDescription` and `NSCameraUseContinuityCameraDeviceType`.
- The iPhone and Mac need the same Apple Account, with Wi-Fi and Bluetooth on. Internet access is not needed. Test this at a venue-like location.

The simpler route is SwiftUI's `importableFromServices` with the "Import from iPhone" menu. Avoid it as the main path: developers report that showing a `Toggle` anywhere in the window disables those menu items (mjtsai.com, August 2024), and this app is full of toggles.

**Prove this in a throwaway app before building the Roster screen.** If in-app capture fails, use a separate small window with no toggles for the menu route.

"Choose file instead" is always available, and so is dropping an image on the preview.

Save the original and a center-cropped 4:3 JPEG of 1200×900. Apply EXIF rotation first. Every screen uses the crop. Images larger than that are never loaded on the public window.

## Entitlements and distribution

The app runs on one known laptop. Build and run it from Xcode, or sign it for local use. If the sandbox is turned on, it needs the serial, camera and user-selected file entitlements.

## Tests

- `DerbyCore`: unit tests for every example in [race-rules.md](race-rules.md), plus property tests that any N from 1 to 100 gives each car each lane exactly once.
- `DerbyStore`: each command leaves an audit row, and a failure part-way leaves nothing.
- `DerbyTimer`: replay recorded logs through the parser.
- `DerbyApp`: snapshot tests for each public scene, including long names, missing photos and no logo.
