# Spike M0.4a: camera harness and owner checklist

**Status: harness built; no verdict.** The harness compiles and its pure helpers are unit-tested. No camera was opened and nothing was observed on hardware. Every statement about camera behavior below is an expectation or a question for the owner. The verdict is M0.4b, written after the owner runs the checklist on the race laptop with real cameras.

The race laptop's macOS version is unknown. The harness builds against the deployment target in `project.yml` (macOS 14.0). Behaviors that depend on the OS version are marked **[OS]**.

Code: `spikes/m0-4a-camera/` (throwaway; never imported by the app, not part of `script/gate`).

## What the harness does

A small AppKit window (no product code, no GRDB):

- Camera picker listing built-in (`.builtInWideAngleCamera`), USB (`.external`) and `.continuityCamera` devices. It updates live from `AVCaptureDevice.DiscoverySession.devices` KVO and the `wasConnected` / `wasDisconnected` notifications, and keeps the selected camera when it is still present.
- Live preview in a 4:3 area (`resizeAspectFill`, so a 16:9 sensor is cropped at the sides). A checkbox switches to the native, uncropped preview (`resizeAspect`).
- **Capture** (Space): `AVCapturePhotoOutput`, JPEG, largest photo dimensions the active format reports. Writes the native file and a centered 4:3 crop of it.
- **Lock focus + exposure** checkbox: sets `.locked` focus and exposure where supported.
- A log on screen, on stdout and in `out/harness.log`. It records authorization changes, device connect and disconnect, `isSuspended` and `isConnected` changes, session start, stop, interruption and runtime error notifications, the active format, supported focus and exposure modes, and for each capture the file name, byte size, type, pixel size and EXIF orientation.

Files go to the folder holding the `.app` (`out/`, gitignored). Set `CAMERA_OUT=/some/dir` to override. If the folder or log cannot be created, the harness shows an alert and exits. File names are `capture-<UTC yyyyMMddTHHmmssZ>-<seq>.jpg` and `...-<seq>-4x3.jpg`. Captures are synthetic test shots; do not commit them.

### Pure helpers (unit-tested)

`swift test` in `spikes/m0-4a-camera/` runs 32 tests, which pass. They cover:

| Helper | Behavior |
|---|---|
| `CameraCatalog.pickable` | Drops suspended devices and duplicate ids; orders built-in, then USB, then Continuity, then by name. |
| `CameraCatalog.selection` | Keeps the previous camera if still present, else the first, else none. |
| `CameraAuthorization` | Maps `AVAuthorizationStatus` raw values; only `authorized` can capture; guidance text. |
| `Crop.centered4x3` | Integer centered 4:3 crop of a source size (1920x1080 gives 1440x1080 at x=240). |
| `PreviewFrame.fit4x3` | Largest centered 4:3 rect inside a container. |
| `CaptureFileName.make` | Deterministic UTC file name with sequence and variant. |
| `PhotoSizing.largest` | Largest supported photo size within a limit; used for `maxPhotoDimensions` on the output and per capture. |
| `OutputDirectory.resolve` | `CAMERA_OUT` override, else the folder holding the `.app`, else `camera-out` beside the executable. |

Screen selection is not part of this harness; the projector spike owns that.

### Build and run

```sh
cd spikes/m0-4a-camera
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./bundle.sh
open out/CameraHarness.app
```

`bundle.sh` wraps the executable in `out/CameraHarness.app`. The camera permission prompt needs a bundle with `NSCameraUsageDescription`; a bare executable's permission would be attributed to Terminal instead. The bundle is ad-hoc signed with hardened runtime and the `com.apple.security.device.camera` entitlement, which `Resources/camera.entitlements` carries. `NO_ENTITLEMENT=1 ./bundle.sh` signs it without the entitlement (see check 32).

Run the built `.app` from Finder or `open`, not by running the inner executable from a shell, so macOS asks for permission on behalf of the harness.

### What changed outside the spike

Nothing. The product `App/Info.plist` already has `NSCameraUsageDescription` and `NSCameraUseContinuityCameraDeviceType`. The harness has its own copy of both in `spikes/m0-4a-camera/Resources/Info.plist`.

## Facts established while building (compile-time only)

- On the macOS 26 SDK used here, `AVCaptureSession.isInterrupted` is marked unavailable on macOS, so the harness cannot poll it. It uses the interruption notifications only; whether they ever fire on macOS is check 9.
- `.continuityCamera` and `.external` exist at the deployment target 14.0. `.externalUnknown` is deprecated since macOS 14 and is not used.
- The product target is configured with `ENABLE_HARDENED_RUNTIME: YES` and has **no entitlements file** (`project.yml`, `App/`). Under hardened runtime a process without `com.apple.security.device.camera` is [INFERENCE] denied camera access. Bead 3.4 must add the entitlement regardless of what check 32 shows (see "What the product Camera capture sheet needs"). Nothing is changed here.
- Toolchain: Swift 6.4.4, macOS 26.7.3 build machine. The harness builds in Swift 5 language mode because AVFoundation types are not fully `Sendable`.

## Checklist for the owner: M0.4b

**The harness requires macOS 14.0 or later** (the deployment target, `LSMinimumSystemVersion` 14.0). On macOS 13 or earlier it will not launch, so none of the items below can be run there; record the macOS version, state that the harness cannot run, and the verdict is NO for the camera sheet on that laptop until it is upgraded or a lower-target harness is built.

Run on the race laptop (the Mac that will run the event), with the real cameras, and the projector if one is attached. Record the macOS version first (`sw_vers`) and note each camera: name, connection (built-in, USB, via hub, iPhone), `device activeFormat` line from the log.

Tick each item and paste the matching log lines into a "M0.4b result" section of this file.

### 1. Permission

1. First launch with permission never granted: the system prompt shows the usage string. Log shows `authorization=notDetermined`, then `requestAccess granted=true` and the picker fills.
2. Deny the prompt. Does the log show `authorization=denied`? The window shows the System Settings guidance and capture does nothing. No crash.
3. With the app running and authorized, **revoke** access in System Settings > Privacy & Security > Camera. Record exactly what happens: app killed and relaunched by macOS, preview freezes, session stops, a runtime error, or nothing. If the app stays up, does `applicationDidBecomeActive` log the new state?
4. Re-grant access, relaunch, and confirm capture works again. **[OS]** note whether macOS asks you to quit and reopen the app.
5. Reset with `tccutil reset Camera app.derby.spike.camera-harness` and repeat 1 if needed. (This resets only the harness.)

### 2. Cameras present

6. Built-in camera: listed as `built-in`, preview shows, capture works. Record its `activeFormat` size and `supportedMaxPhotoDimensions`.
7. USB webcam: listed as `external`. Record the same lines. Try each USB port and a hub.
8. **Continuity Camera** (iPhone as webcam): record the iPhone model and iOS version. Does it appear as `continuityCamera` without any user step in Control Center or the menu bar? Is it listed only when the phone is nearby, unlocked, on the same Apple ID, with Wi-Fi and Bluetooth on? Does it vanish when the phone is locked or walks away? **[OS]** Continuity Camera needs macOS 13 or later on the Mac and iOS 16 or later on the phone. [INFERENCE] The `NSCameraUseContinuityCameraDeviceType` key is expected to be required for the app to see it when built against a recent SDK; this harness sets it. On macOS 13 the type exists but the harness cannot run (see below); on macOS 14 or later it is available to the harness.
9. A Mac with no built-in camera or a closed lid (clamshell): is the built-in camera absent or listed with `isSuspended=true`? The harness hides suspended devices.

### 3. Unplug and replug

10. With the USB camera previewing, unplug it. Record which lines appear and how fast: `device wasDisconnected`, `isConnected=false`, `session didStopRunning`, `session runtimeError`. Does the window stay responsive, with no crash and no CPU spin (Activity Monitor)? Does the picker drop the camera and select another or none?
11. Capture while the camera is unplugged or just after: the harness should refuse or log an error, not hang.
12. Replug into the same port. Does `wasConnected` fire, does the picker list the camera again, and does the preview resume by itself or only after you pick it? Is `uniqueID` the same as before? Try a different port: same `uniqueID` or a new one?
13. Unplug and replug the iPhone cable or walk the phone out of range and back (Continuity Camera), same questions.
14. Repeat 10-12 five times quickly. Any stuck state that needs an app restart?

### 4. 4:3 crop versus native sensor

15. For each camera, record the native `activeFormat` size and the native photo size in the saved file. Typical webcams are 16:9 (1920x1080, 1280x720); the built-in and iPhone modes can be 4:3.
16. Toggle "Native preview". Compare the 4:3 preview with the native view: the 4:3 area should lose only the sides of a 16:9 image. Does the subject (a car on a stand) stay fully inside the 4:3 area at the framing you would actually use?
17. Open the `-4x3.jpg` file next to the native file. Is the crop centered and upright? Does its pixel size equal the helper's expected size (1920x1080 native gives 1440x1080)? Check one portrait-oriented capture too (EXIF orientation not 1).
18. Is a 4:3 crop enough resolution? Record the cropped size for each camera. Is a 1080-line webcam good enough for the car photo, and is the iPhone visibly better?
19. Does any camera offer a native 4:3 format that the harness is not choosing? The harness uses the session's default `.photo` preset. Record any `activeFormat` change after picking a different preset, if you try one.

### 5. Capture file format and size

20. Record, per camera: the log's `type=` (expect `public.jpeg`), byte size, pixel size and `exifOrientation`. Typical size in MB for native and for the 4:3 crop at quality 0.9.
21. `photoOutput codecs=` list: is HEIC offered? The harness forces JPEG. **[OS]** note if the list differs from what you expect.
22. Does the file open in Preview and show the right way up? Is color reasonable under the event lighting?
23. Time from pressing Capture to the `saved` log line. Is it under a second? Does a rapid double press produce two files or an error?

### 6. Focus and exposure

24. Read the `device focus:` and `device exposure:` log lines for each camera: which modes and points of interest are supported. Fixed-focus webcams will report few.
25. Continuous autofocus on a car at 30 to 60 cm: does it hunt? Is the image sharp at capture time?
26. Tick "Lock focus + exposure": does the log show `focus=` and `exposure=` change, and does the preview stay steady? Untick to return to continuous.
27. Change the room light (lights on, projector on, one lamp). Does exposure react? Is a locked exposure better or worse for the photo?

### 7. Session interruption

28. While previewing, start a FaceTime or Photo Booth call that uses the same camera. Record whether `session wasInterrupted` fires on macOS, with which reason, whether the preview freezes or goes black, and whether `interruptionEnded` fires when the other app releases it. Which app gets the camera?
29. Sleep the lid or put the Mac to sleep with the harness running, then wake. Does the session restart on its own? Any log lines?
30. Close and reopen the window and the app: does the camera light go off when the app quits?
31. Connect the projector (second screen) and drag the window across: does the preview keep running without a glitch? Does the camera still work with the projector in mirror mode and in extended mode?

### 8. Hardened runtime and entitlement

32. Observation only: `NO_ENTITLEMENT=1 ./bundle.sh`, relaunch: is the permission prompt shown, is the camera available? Record the result, then rebuild without the variable. It does not change the 3.4 requirement to add the entitlement.

## What the product Camera capture sheet (bead 3.4) needs to know

Stated as design inputs; each rests on a checklist item above and is not yet confirmed.

1. **Permission states are four, not two.** Handle `notDetermined` (request on first open of the sheet), `denied`, `restricted` and `authorized`. For `denied` and `restricted` show the guidance and a button that opens System Settings; do not retry the prompt. `CameraAuthorization` in the spike is a working model. Items 1-5 decide what revocation while open looks like.
2. **Entitlement (required).** Bead 3.4 MUST add a product entitlements file containing `com.apple.security.device.camera` = true and wire it with `CODE_SIGN_ENTITLEMENTS` in `project.yml`. Keep hardened runtime on and keep the existing plist keys. Verify on the signed product app: `codesign -d --entitlements - DerbyApp.app` shows the key, and the permission prompt, preview and capture work. The no-entitlement run (item 32) is an observation only; it does not decide whether to add the entitlement.
3. **Plist keys.** `NSCameraUsageDescription` is present; keep `NSCameraUseContinuityCameraDeviceType` if Continuity Camera is wanted (item 8).
4. **Device list is live.** Use discovery session KVO plus connect and disconnect notifications; keep the chosen camera across refreshes, fall back to the first one when it disappears (`CameraCatalog.selection`). Hide suspended devices.
5. **No camera is a valid state.** The sheet needs a "no camera" message and should still allow importing a photo file if the spec has that; check the spec before adding it.
6. **Crop to 4:3 at save time.** Webcams are often 16:9, so the preview must show the same 4:3 area that will be saved. The harness preview and `Crop.centered4x3` do this; the car photo framing is item 16.
7. **Capture is asynchronous and can fail.** Disable the button while a capture is in flight and show errors; test items 11, 23.
8. **Interruption cannot be polled on macOS** (`isInterrupted` is unavailable); the sheet depends on notifications only, whose behavior is items 28 and 29.
9. **Photos are never committed.** Real photos of children are private (AGENTS.md); fixtures for tests must be synthetic.
10. **Storage.** Item 20 gives the real size per photo; use it to choose whether to store the native or only the cropped JPEG in the event file.

## M0.4b acceptance gate

**YES (camera capture is viable on the race laptop) requires all of these, on real hardware:**

- **A. Runs.** The harness launches on the race laptop's macOS (14.0 or later) and the permission prompt appears and can be granted (items 1, 4).
- **B. Preview and capture.** At least one camera that will be used at the event (built-in or USB) shows a live preview and saves a JPEG that opens upright (items 6 or 7, 20, 22).
- **C. 4:3 result.** The 4:3 crop is centered, upright, and frames the car acceptably at usable resolution (items 16, 17, 18).
- **D. Denied handling.** Denying or revoking permission does not crash the harness and the state is reported (items 2, 3).
- **E. Unplug recovery.** For the camera used, unplug is observable, there is no crash or CPU spin, and replug brings the camera back, by itself or after re-picking it (items 10, 12).

**Optional or not applicable** (does not fail the gate; record "not tried" or "N/A"): Continuity Camera (items 8, 13) if no iPhone or the laptop is older than macOS 13 per the plist; the second camera type; hub tests (7); projector tests (31); focus and exposure lock (26, 27); interruption by another app (28); sleep and wake (29); the no-entitlement run (32); item 5.

**Failure consequences:**

- A fails: NO for the laptop; record the macOS version. The product needs a different laptop or a lower target.
- B fails for every camera: NO. The sheet would need a file-import fallback; say which if any camera worked in another app.
- C fails (subject cut off, or too little resolution): NO for the plain 4:3 crop; record whether the native format or a different camera fixes it. The sheet would have to show the native frame and crop later.
- D fails (crash or hang on denied/revoked): NO until the sheet handles it; record what happened.
- E fails (silent unplug, or replug needs an app restart): NO for automatic recovery; the sheet would need a Retry/Refresh button. Record whether picking the camera again recovers.
- A crash or sustained CPU spin in D or E is a NO even if the signals arrive.

**Settings are recorded separately from the verdict:** per-camera native size, photo size, file size, focus and exposure support.

## M0.4b result (owner fills in)

Copy this block, one per run.

```
### Environment
macOS version (sw_vers):
Mac model and built-in camera:
Cameras tried (name, connection, activeFormat, native photo size):
iPhone model / iOS (if used):
Projector attached (mirror / extended / none):
Harness commit and bundle (with or without entitlement):

### Evidence
Item number -> result and the log lines (paste from out/harness.log):
Sample file names, sizes, pixel sizes, exifOrientation:
Screenshots (synthetic scenes only; no people):

### Verdict
YES / NO (apply the gate above):
Which gate conditions A-E passed or failed:

### Selected approach
Camera(s) for the event and why; native versus 4:3 crop; locked or continuous focus and exposure:

### Limitations
What the evidence does not cover (one macOS version, one laptop, lighting, one run):

### Untested assumptions
Each [INFERENCE] above that was not checked, and anything marked "not tried":
```

## Bead 3.4: Camera capture sheet (built against the default; M0.4b pending)

The sheet is built on the documented defaults, without a verdict: a 4:3 centered preview, a photo through `AVCapturePhotoOutput` as JPEG, and the `Roster` "Take photo…" button. Nothing here was tried on hardware; the AVFoundation class (`AVCaptureProvider`) is untested by design and everything else runs against `FakeCaptureProvider`.

- **Entitlement.** `App/Derby.entitlements` holds `com.apple.security.device.camera`, wired by `CODE_SIGN_ENTITLEMENTS` in `project.yml`. Hardened runtime stays on. A `BundleTests` case asserts the running app holds it. The owner should also run `codesign -d --entitlements - DerbyApp.app` on the built app. `NSCameraUsageDescription` and `NSCameraUseContinuityCameraDeviceType` were already in `App/Info.plist`.
- **Capture path.** The sheet writes the JPEG to a temporary file and hands it to `RosterModel.attachCapture`, which uses the 3.2 pipeline (`RaceEngine.setPhoto`: EXIF rotation, centered 4:3 crop, 1200x900). For an unsaved racer the model keeps a copy until the racer is saved or the form moves on. The sheet deletes its own file in every case.
- **Permission.** All four states are handled. `notDetermined` asks once; `denied` and `restricted` show guidance and (for denied) "Open System Settings"; the app re-checks when it becomes active, so revoking and regranting works while the sheet is open. "Choose file instead…" is always offered, as is "Try again".
- **Seams that M0.4b can change** (each is one place):
  - Framing (check C): `CameraFraming` in `CameraPreview.swift` (aspect ratio and `videoGravity`). If a plain 4:3 crop frames the car badly, change it to the native aspect and `.resizeAspect`; the saved photo is still cropped by the pipeline.
  - Recovery (check E): the "Try again" button and the `CameraSheetModel` reload on connect and disconnect notifications already cover manual re-pick. If replug needs more, it belongs in `CameraSessionDriver.start`.
  - Focus and exposure lock (items 26, 27): not built; add in `AVSessionBackend.setInput` if the owner wants it.
  - Interruption (items 28, 29): only notifications are used (`wasInterrupted`, `runtimeError`); they put the sheet in "The camera stopped" with Try again.
- **Owner checks left:** built-in camera, a USB camera, an iPhone through Continuity, the permission prompt, deny and revoke, unplug and replug.
