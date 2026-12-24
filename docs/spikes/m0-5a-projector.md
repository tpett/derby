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

## AirPlay extended display

**Owner decision:** the race projector is an AirPlay display used as an extended display (System Settings > Displays, then "Use as" separate display), on a Mac running macOS 15 or macOS 26, with no wired display. Nothing below has been observed on that setup; every row marked UNVERIFIED must be checked with the list at the end of this section.

### What is known

| # | Fact | Source |
|---|---|---|
| 1 | `NSScreen.screens` must not be cached. Screens can be added, removed or reconfigured at any time, and the app is told with `didChangeScreenParametersNotification`. Index 0 is the primary screen, the one with the menu bar. | [NSScreen.screens](https://developer.apple.com/documentation/appkit/nsscreen/screens) |
| 2 | The notification is posted on the main actor when the display configuration changes, from the Displays settings or programmatically. It has no `userInfo`, so it says nothing about which display changed. | [didChangeScreenParametersNotification](https://developer.apple.com/documentation/appkit/nsapplication/didchangescreenparametersnotification) |
| 3 | Apple documents no count or timing for those notifications. Other Mac apps coalesce them: AltTab throttles 200 ms, a Hammerspoon issue shows 0.25 s. That is practice, not a guarantee. A burst while an AirPlay display connects is plausible. | [AltTab](https://github.com/lwouis/alt-tab-macos/blob/master/src/events/ScreensEvents.swift), [Hammerspoon #3597](https://github.com/Hammerspoon/hammerspoon/issues/3597); burst size UNVERIFIED |
| 4 | An AirPlay display can be added as another display or as a mirror; Apple's Displays settings offer "Use as" per display, with mirror or extended desktop. Option-dragging one display onto another mirrors them. | [Extend or mirror your Mac desktop](https://support.apple.com/guide/mac-help/extend-mirror-mac-desktop-multiple-displays-mchlb5f905a1/mac) |
| 5 | A review of an Apple TV as an extended Mac display (2023) found latency low, resolution and scaling settings available as for a wired display, and a manual reconnect each time the Mac is used. No numbers were given. | [XDA Developers](https://www.xda-developers.com/apple-tv-mac-display-pros-cons) |
| 6 | A community answer says AirPlay screen mirroring is 30 fps, 1080p, SDR. That is a forum claim about mirroring, not Apple documentation. Another user reports 3840 x 2160 as the maximum for an AirPlay extended display on a recent Mac. Treat both as anecdotes. | [Apple Community](https://discussions.apple.com/thread/255477555), [Ask Different](https://apple.stackexchange.com/questions/302336/maximum-screen-resolution-with-airplay-extend-display-on-the-apple-tv-4k) |
| 7 | `CGDirectDisplayID` can persist across processes and typically stays constant until restart. Quartz assigns it from vendor, model, serial and IORegistry position. It is not a durable identity. | [CGDirectDisplayID](https://developer.apple.com/documentation/coregraphics/cgdirectdisplayid) |
| 8 | The display UUID from `CGDisplayCreateUUIDFromDisplayID` was reported stable across reconnects, reboots and ID renumbering for BetterDisplay virtual displays. For two same-model wired panels on one Apple silicon Mac, the UUID stayed with the Mac's display engine, so after a reconnect it could point at the other panel. | [Sunshine PR #6023](https://github.com/SunshineStream/Sunshine/pull/6023), [DéjàView investigation](https://github.com/morrissimo/dejaview/blob/main/docs/display-identity-investigation.md) |
| 9 | Connecting an AirPlay display needs the receiver to be discovered first. System Settings only discovers receivers while it is the frontmost app, and quitting it right after choosing the device aborted a connection. Reported on macOS 27.2.1. | [airplay-screen internals](https://github.com/drumandbytes/airplay-screen/blob/main/docs/internals.md) |
| 10 | A user on macOS 12.6.2 reported that an AirPlay extended display did not turn off when the Mac was idle. An older thread reports AirPlay disconnecting when the Mac sleeps. Both are anecdotes on other macOS versions. | [Ask Different 451976](https://apple.stackexchange.com/questions/451976/turn-off-displays-when-inactive-even-when-connected-to-airplay), [Apple Community 4980294](https://discussions.apple.com/thread/4980294) |
| 11 | `NSScreen.localizedName` for an AirPlay display (probably the receiver's name). | UNVERIFIED |
| 12 | The UUID of an AirPlay display staying the same after disconnect and reconnect, after wake, and after the receiver is restarted. | UNVERIFIED |
| 13 | Size and backing scale of the `NSScreen` (1920 x 1080 at 1x, 3840 x 2160 at 1x or 2x, or a scaled mode), and whether the receiver or the Mac chooses it. | UNVERIFIED |
| 14 | A borderless window above the menu bar covering the AirPlay screen, versus native full screen, and the effect of "Displays have separate Spaces". | UNVERIFIED |
| 15 | Whether the AirPlay display disconnects on its own when idle, when the Mac or the receiver sleeps, or when Wi-Fi drops, and how soon `NSScreen` and the notification follow. | UNVERIFIED |
| 16 | Frame rate and end-to-end delay of an extended AirPlay display, and whether the 0.4 s scene fade looks smooth over it. | UNVERIFIED |

### What the app does about it

- **Possible bursts.** A lost display hides the window at once, because AppKit may already have moved a window off a vanished screen onto the laptop. Showing or moving the window waits until the screen list has been quiet for `ProjectorHost.settleInterval` (1 s). Wake from sleep re-checks the screens too.
- **Identity.** The remembered display is matched by UUID. If it is missing and exactly one non-main display has the remembered name and size, the window stays hidden and Race Control shows a warning with a "Use ..." button. Nothing is ever put on the main screen on its own. The remembered name and size are refreshed whenever the window is shown.
- **Resolution change.** A new frame for the same display moves the window after the same settle delay. The scenes are drawn at 1920 x 1080 and scaled to fit, with bars for other ratios; 1280 x 720, 3840 x 2160, 16:10 and ultrawide sizes are unit-tested.
- **Sleep.** The `ProcessInfo` activity is held from open to close, including while the window is hidden because the display is gone.
- **Disconnect warning.** The Race Control warning is a large card at the top of the screen with a title and the next step. The Projector panel shows the same card.
- **Test pattern.** It prints the display name, size in points, scale, backing pixel size (points times scale, not necessarily what the receiver outputs) and how much the scenes are scaled, so the operator can compare it with what the Displays settings say.
- **Not changed: scene fade.** Nothing found justifies removing the 0.4 s fade. It already turns off under macOS Reduce Motion. Step 6 below decides whether to ship a setting.

### Manual checklist for the AirPlay projector

Needs the race Mac, the AirPlay receiver and the projector. Record the macOS version (15 or 26, with build), Mac model, receiver model and whether it is on Ethernet or Wi-Fi. Mark each step PASS, FAIL or NOT RUN with the numbers asked for. Keep screenshots out of the repo if they show children.

1. **Connect.** System Settings > Displays > add the AirPlay display, then set "Use as" to a separate display, not a mirror. Expect it listed as its own display. Report: its name, the resolution and scale the Displays settings show, and how many seconds the connection took.
2. **Open the public screen.** Run `projector-spike --list` (or open Derby's Projector panel) and note the display's UUID and name. In Derby choose Open Public Screen. Expect the window on the AirPlay display, nothing covering the laptop. Report: whether the Projector panel names the AirPlay display, and whether the menu bar or Dock shows over the window.
3. **Test pattern.** Show the test pattern. Expect all four edges of the cream border visible on the projector, the dashed margin inside it, and the name and size lines matching step 1. The backing pixel figure is points times scale; it can differ from the output resolution the receiver reports, so report both. Report: which edges are cut off (overscan), the size line as printed, and a photo of the projector.
4. **Letterboxing.** Note whether bars appear for the receiver's aspect ratio. If the receiver offers a lower resolution, switch to 1280 x 720 and then to the highest mode. Expect the pattern to stay centred with even bars, text sharp. Report: each resolution tried, the pattern size line, and any blur.
5. **Rehearsal heat.** Stage and run a simulated heat with Now Racing on screen. Expect the lanes to move in step with Race Control. Report: your judgement of delay in seconds against the laptop, and any stutter.
6. **Scene changes.** Switch between Welcome, Now Racing, Heat Result and Standings several times. Expect clean cross-fades. Report: whether fades stutter or tear. Then turn on System Settings > Accessibility > Display > Reduce motion and repeat; report whether the cuts look better.
7. **Disconnect mid-session.** With a heat on screen, turn the receiver off (or choose Disconnect in Displays). Expect, within a few seconds: the public window gone from the laptop at once, the large warning on Race Control, racing and timing unaffected. Report: seconds until the warning, whether the window ever appeared on the laptop, and a screenshot of Race Control.
8. **Reconnect.** Connect again as in step 1. Before disconnecting in step 7 and again after reconnecting, run `projector-spike --list` and save both outputs, because the Projector panel shows names, not UUIDs. Expect the window to return to the AirPlay display about one second after it settles, no operator action. If instead a "Use ..." warning appears, the UUID changed: press the button and report both `--list` captures. Report: seconds from connecting to the window returning, and whether it flickered.
9. **Reconnect with a power cycle.** Turn the receiver off and on, and reconnect, capturing `projector-spike --list` before, while it is away and after. Expect the display to be absent from the list while it is off, and the window to hide with the warning, then return (or offer "Use ...") after reconnecting. Report whether the same UUID came back.
10. **Sleep and wake.** With the public screen open and no heat running, put the Mac to sleep from the Apple menu, wait one minute, wake it. Expect the AirPlay display to return, or a warning if it does not. Report: whether the display reconnected by itself, how long it took, whether the window returned, and the `projector-spike --list` UUID before and after.
11. **Idle.** Set the display sleep time to its shortest, leave the public screen open and idle for twice that time. Expect the projector to stay lit. Report: `pmset -g assertions` output, whether the projector blanked or the AirPlay display disconnected, and the Mac and receiver power settings.
12. **Change the AirPlay resolution.** In Displays, change the AirPlay display's resolution with the window open. Expect the window to follow within a couple of seconds, with no flapping on and off. Report: the number of window moves you saw, the final size line on the test pattern, and any time the window covered the wrong screen.
13. **Mirroring toggle.** Switch "Use as" to mirror. Expect the window hidden and the "Displays are mirrored" warning. Switch back. Expect the window to return. Report any step that left the laptop display covered.
14. **Spaces setting.** Repeat steps 2 and 7 with "Displays have separate Spaces" on and then off (needs a logout). Report any difference.
15. **Screenshots.** Race Control during step 7; the Projector panel after step 8; a photo of the test pattern at the final resolution; `projector.log` if the spike was used.

Report back as one table: step, PASS, FAIL or NOT RUN, and the numbers above, plus the macOS build and receiver model.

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

- Step 18 (AirPlay) is optional for the borderless and native full screen verdicts. The race projector is AirPlay, so the checklist in "AirPlay extended display" above is required for the event.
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
