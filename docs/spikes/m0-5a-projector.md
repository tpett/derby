# Spike M0.5a: projector window harness

**Status: harness built; no verdict.** The verdict (M0.5b, `derby-fsd.8`) needs the owner to run the checklist below on the race laptop with a real projector. Nothing about display, mirroring, Spaces, cursor or sleep behaviour has been observed yet. The target macOS version of the race laptop is unknown, so everything marked **OS-dependent** must be recorded with the version it was seen on.

Code: `spikes/m0-5a-projector/` (throwaway; never imported by the app).

- `ProjectorCore` (library, pure Foundation/CoreGraphics, unit-tested): screen identity by UUID, screen resolution with fallback, borderless frame computation, remembered-screen store over an injected storage.
- `projector-spike` (AppKit executable, not unit-tested): a control window plus the projector window in two modes.

Built against the deployment target in `project.yml` (macOS 14.0).

## What was verified without hardware

- `swift test` in the spike directory: 20 pure-helper tests pass.
- `swift build` succeeds; `projector-spike --list` runs on a one-display Mac and prints the screen list and resolution (`unavailable`, as expected with only the main screen). The AppKit window code has **not** been run.

## Running

```sh
cd spikes/m0-5a-projector
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run projector-spike
```

`--list` prints OS version, "Displays have separate Spaces", mirroring state, every screen with its UUID and the stored choice, then exits. The control window has:

- A screen pop-up. Opening a mode remembers the chosen screen's UUID in `UserDefaults` (`projectorDisplayUUID`). On launch and on every screen change the pop-up preselects the remembered screen, or the first non-main screen.
- **Open borderless**: a `.borderless` window, level above the menu bar, framed to the chosen `NSScreen.frame`. Reflows on screen changes: back on the remembered screen when it returns, onto the first non-main screen if the remembered one is gone, hidden when no non-main screen exists.
- **Open native full screen**: a titled window with `.fullScreenPrimary`, moved to the chosen screen, then `toggleFullScreen`. macOS owns placement afterwards; the harness only logs.
- Pointer-hiding, `ProcessInfo` activity and `IOPMAssertion` checkboxes (independent, applied while the projector window is open).
- Esc closes the projector window. **Log snapshot** and **Forget remembered** buttons.

Every event is logged to the window, stdout and `out/projector.log` (gitignored): `<UTC ISO-8601 ms> evt <text>`. `didChangeScreenParameters` logs the OS, Spaces setting, mirroring state and every screen with its UUID, frame and main flag, then what the harness did about it. Window screen, full-screen and occlusion notifications are logged too.

## Owner checks

Record the macOS version and display connection (HDMI, USB-C, AirPlay) for each run. Mark each line PASS/FAIL with a note. Use `pmset -g assertions` and the log; nothing here has been observed.

### Setup

1. Note macOS version, laptop model, projector, cable and adapter. Run `projector-spike --list` with the projector connected; note both UUIDs.
2. System Settings, Desktops & Dock (Mission Control): note "Displays have separate Spaces". **OS-dependent**: its location and default vary by version. Run the checks below once with it on and once with it off. Changing it needs a logout.

### Borderless mode

3. Extended display, Spaces on. Choose the projector, Open borderless. Does the window cover the whole projector, including the menu bar and Dock area? Is the laptop display unaffected, still showing the control window?
4. Relaunch the spike. Is the projector preselected from the remembered UUID? Move the projector to a different port or change its arrangement; is it still found (the UUID, not the index)?
5. Repeat step 3 with Spaces off. Any difference (menu bar showing on the projector, window on the wrong screen)?
6. Switch Mission Control to another Space on the laptop, and on the projector. Does the borderless window stay put?
7. Cmd-Tab to another app, then back. Does the window stay on top of the projector? Does the Dock or menu bar appear over it?
8. Change the projector's resolution (System Settings). Does the log show `didChangeScreenParameters` and does the window follow the new frame?

### Native full screen mode

9. Open native full screen on the projector, Spaces on. Does the projector go full screen with the menu bar hidden? Does the laptop display stay usable? **OS-dependent.**
10. Repeat with Spaces off. Does the laptop display blank or go to a gray Space? This is what `architecture.md` guesses; record whether it happens. **OS-dependent.**
11. Can the operator still use the control window on the laptop while the projector is full screen? Does Esc exit it?
12. Pick one of the two modes for the product and say why. Prefer borderless unless it fails 3 to 8.

### Unplug, replug, mirroring

13. Borderless open on the projector. Unplug the cable. Record: does `didChangeScreenParameters` fire, how soon, and does the log say "hiding window"? Does the laptop stay usable, with nothing stuck over it?
14. Replug. Does the notification fire, does the log say "restoring window", and does the window return to the projector at full size, in how many seconds? Try a different port.
15. Unplug and replug while in native full screen. Where does the window end up (laptop, a new Space, closed)? Does the app recover without a relaunch?
16. Turn on mirroring (Displays settings, or Cmd-F1). Does the log show `mirroring=true`, and what do `active` and the screen list contain? Is the projector still listed as its own `NSScreen`? Turn it off and see that the extra screen returns.
17. Is the Mac's built-in display's main flag correct when the projector is the primary display? If the primary is swapped, does "first non-main" still pick the projector?
18. AirPlay display as a separate display (if available): does it appear as another screen with its own UUID, and does the UUID stay the same after reconnecting?
19. Sleep or lock the laptop with the projector connected and wake it. Does the projector window come back correctly? Does the UUID stay the same after wake?

### Cursor hiding

20. Pointer hiding on. Move the pointer onto the projector window. Is it hidden? Is it shown again when it leaves, and when the window closes or is hidden by an unplug? If hidden pointer counts get out of step, the log shows each hide and show.
21. Does the pointer reappear when it is moved while still on the projector, and does that matter? Does a mouse click on the projector window keep it hidden?

### Sleep

22. Tick **ProcessInfo activity** only, open the window, run `pmset -g assertions`. Is there an assertion naming "Derby projector spike M0.5a" for display sleep and for idle system sleep? Close the window; is it gone?
23. Untick it, tick **IOPMAssertion** only, repeat 22.
24. With either held, set Displays "Turn display off after" to its shortest time in Lock Screen settings (**OS-dependent** name and location) and wait that long. Does the projector stay lit? With neither held, does it blank? Restore the setting afterwards.
25. Quit the spike with a hold active. Is the assertion released?
26. Choose one of the two sleep mechanisms for the product.

## M0.5b acceptance gate

Each mode gets its own verdict. **YES for a mode requires all of its conditions on the real laptop and projector.** Mark every step PASS, FAIL, N/A or NOT RUN. N/A needs a reason. NOT RUN counts as a failure for required conditions.

### Borderless mode: YES requires

- **A. Coverage.** The window covers the whole projector, including the menu bar and Dock region, and the laptop display stays usable (steps 3, 4). Required with Spaces on **and** with Spaces off, or the result states which setting is required.
- **B. Stays put.** It stays on the projector through Space switches and Cmd-Tab (steps 6, 7).
- **C. Identity.** The UUID finds the projector after relaunch and after moving ports (step 4).
- **D. Resolution change.** The window follows a projector mode change (step 8).
- **E. Unplug and replug.** No crash, nothing left covering the laptop, and the window returns to the projector at full size after replug (steps 13, 14, 19).
- **F. Pointer.** Hidden over the window and shown again on leave, close and unplug (steps 20, 21).
- **G. Sleep.** At least one mechanism keeps the projector lit past the shortest display-off time and releases on close and quit (steps 22 to 25).
- **H. Mirroring.** The mirrored state is detectable from the log (step 16).

### Native full screen mode: YES requires

- **A.** The projector goes full screen and the laptop stays usable with Spaces on (steps 9, 11).
- **B.** The same with Spaces off, or the result states that Spaces must be on (step 10).
- **C.** Unplug and replug recovers without a relaunch (step 15).
- **D.** F and G above also hold.

### Optional and N/A

- Step 18 (AirPlay) is optional; NOT RUN does not fail a mode. The product still prefers a wired connection.
- Step 17 is N/A if the projector cannot be made the primary display.
- Step 5 is N/A if the Spaces setting cannot be changed on the laptop; say so.
- Step 24 is N/A for a mechanism that step 22 or 23 showed does not hold an assertion.

### Failure consequences

- **Borderless fails A, B or E:** the public window is not reliable in that mode. Record what happened; the product must then use native full screen, or the operator needs a documented setup constraint.
- **Borderless fails only with Spaces on or off:** YES with that setting required, stated as a limitation in the operator setup notes.
- **Both modes fail A or E:** verdict NO. The projector would need another approach, for example an `NSWindow` at a shielding level, which has not been tried; record it as untested.
- **Native full screen blanks or strands the laptop display:** NO for native full screen.
- **Failing F:** a pointer that sticks visible is a defect to fix in 6.2, not a NO, provided hiding works at all. If it can never be hidden over the window, record it as a limitation.
- **Failing G for both mechanisms:** NO for sleep blocking; 6.2 would then ask the operator to change the sleep settings.
- A crash or a lasting CPU spin during E is a NO even if the signals arrive.
- Any result seen on one macOS version is a limitation for others; do not generalise.

### Result template

Copy under a new "M0.5b result" heading in this file.

```
Environment: macOS <version, build>; laptop <model>; projector <model>; connection <HDMI|USB-C|AirPlay>, adapter <...>;
  Displays have separate Spaces: <on|off|both tested>
Evidence: <log excerpts from out/projector.log, pmset -g assertions output, photos kept off the repo if they show children>
Step results: 3 <PASS|FAIL|N/A|NOT RUN> <note>; 4 ...; ... 26 ...
Borderless verdict: <YES|NO|YES with condition> <reason, tied to gate letters>
Native full screen verdict: <YES|NO|YES with condition> <reason>
Selected approach: <borderless|native full screen> because <...>
Unplug policy: <hide|leave|fallback>
Sleep mechanism: <ProcessInfo activity|IOPMAssertion|both>
Limitations: <setting requirements, OS-version differences, ports that failed>
Untested assumptions: <e.g. AirPlay, other macOS versions, sleep/wake, a second projector>
```

## Notes for the product Public window host (bead 6.2)

These come from the architecture notes plus what the harness separates out; hardware behaviour is still to be confirmed by the owner checks.

1. **Reuse the pure rules, not the spike code.** Remember the display as a UUID string (`CGDisplayCreateUUIDFromDisplayID`, upper-cased). Resolve it against the current screens by UUID, never by index. When the remembered display is missing, a fallback must not be the main screen (the operator's laptop). The tested helpers are in `spikes/m0-5a-projector/Sources/ProjectorCore/`; the product versions live under `App/` with their own tests.
2. **Frame**: the borderless frame is `NSScreen.frame` (not `visibleFrame`), rounded outward to whole points. Screen origins can be negative.
3. **Reaching the window**: SwiftUI cannot position the window on a display. The host needs an `NSViewRepresentable` that finds its `NSWindow` and sets style mask, level, frame and a delegate. A borderless `NSWindow` must override `canBecomeKey` or it will not take key events. If the host's window is a SwiftUI `Window` scene, changing its style mask after creation is untested here; the spike creates an `NSWindow` directly.
4. **Screen changes**: observe `NSApplication.didChangeScreenParametersNotification`, re-resolve, and reposition only when the target frame differs from the window's, which prevents loops. Keep the race running with the window hidden or parked; warn on Race Control; restore on return.
5. **Pointer**: hide with `NSCursor.hide()` / `unhide()` in balanced pairs from tracking-area enter/exit, and always unhide on close, hide-by-unplug and app deactivation. The hide count is global and unbalanced calls stick.
6. **Sleep**: take the hold when the window opens and release it when it closes or the app quits. `ProcessInfo.beginActivity` and `IOPMAssertion` are both exercised in the harness; which one to ship is decided in M0.5b.
7. **Mirroring**: detect with `CGDisplayIsInMirrorSet`; the operator is told to switch to an extended display.
8. **OS-dependent**: native full screen versus the "Displays have separate Spaces" setting, menu-bar and Dock behaviour for a borderless window, where the settings live, and window placement after wake or replug.
9. **Entitlements and Info.plist**: the harness needs none. It is not sandboxed and has no bundle; the product's entitlements are not tested here.

## Bead 6.2 defaults while M0.5b is pending

The public window host is built before the owner's verdict. It uses the documented defaults and keeps the two verdict-dependent choices in one place each:

- **Window mode: borderless.** `ProjectorWindowMode.chosen` in `App/Sources/Public/Host/ProjectorWindow.swift`. `.nativeFullScreen` is implemented behind the same switch. Nothing else reads the mode.
- **Sleep: `ProcessInfo` activity.** `ActivitySleepBlocker` in `ProjectorHost.swift`, behind the `SleepBlocker` protocol. An `IOPMAssertion` variant would replace that one class.
- **Unplug policy: hide.** Losing the remembered display hides the window and warns on Race Control; it never moves to another screen. It returns when the display does. If the owner prefers a fallback, `ProjectorPlanner.plan` is the only place to change.
- Nothing about the window has been run on a real projector. The AppKit driver (`AppKitProjectorDriver`) is not unit-tested; the planner, host, pointer and sleep logic are, with fakes. When the owner fills in the M0.5b result, change `chosen` if the verdict differs and note any limitation here.
