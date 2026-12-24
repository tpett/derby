# Visual QA

The first look at the built app. A snapshot harness renders each screen with synthetic data; the PNGs were read one by one and compared with the mockups in [screens/](screens/). Where a mockup and [screens.md](screens.md) disagree, screens.md wins and the difference is flagged.

## The harness

`App/Tests/Visual/`. `script/visual-qa` renders every screen to PNGs (`VisualQAExportTests`, skipped unless `DERBY_VISUAL_QA_EXPORT=1`, which the script sets). `script/gate` runs only `VisualQASmokeTests`: four representative screens rendered and checked for size and content, with no files written.

- Two synthetic events are raced once per test process through the real engine, closed, and copied into a folder of each test's own; a test opens only the sessions and builds only the shots it asks for. They are built through the real engine on a fixed step clock, using the rehearsal fill (`RehearsalEvent.fill`, seed 2027, 24 invented racers): **mid-race** (check-in done, schedule built, heats 1 to 6 accepted, heat 7 running with a stub timer's result waiting for review and a refused second result as a timer notice, three judges with votes including a tie) and **finished** (all 21 heats accepted, a tie for first in one level, a champion race built and mostly raced). The management screens render through `ManagementView` with a real `EventSession`.
- Public scenes cannot be hosted in the public window yet, so each scene view is built from the engine snapshot (`PublicSceneData`) and rendered directly at 1920x1080, with and without synthetic gradient photos.
- Rendering uses an `NSHostingView` in an off-screen window that inherits the process appearance the app pins at launch (light), composited over the window background, one pixel per point. `DERBY_VISUAL_QA_SYSTEM_APPEARANCE=dark script/visual-qa` simulates a dark Mac and the pinned light look must still render; `FixedAppearanceTests` assert it by pixel sampling. Bundled Open Sans comes from the app bundle the tests are hosted in.
- The export asserts that every shot renders, is the requested size and is not one flat color. It writes no goldens. Each run creates its own folder, `<timestamp>-<id>`, under `.build/visual-qa/` (git-ignored) or `$DERBY_VISUAL_QA_DIR`, deletes nothing, and prints its path (`VISUAL-QA screenshots: ...`).
- Layout invariants that must hold on every run (lane rows present, long names clear of time fields, standings footer on screen, essential actions inside the 1440 window) are asserted from the accessibility tree and frames in `App/Tests/Layout/`, not read from the PNGs.

Run the export: `script/visual-qa`. Paths below are under the run folder it prints.

Limits to know about:

- The system sidebar material is not captured off screen: in the full-window renders the sidebar column is a blank white panel. `admin-sidebar.png` renders the same `EventSidebar` view alone, so the sidebar findings below are from that image and the code.
- Fixed inputs: both events run on step clocks (building, then a second clock for the reopened sessions), so the audit log, timer log and heat times are repeatable; the session is given an empty serial port list, so the machine's devices never show. Still not fixed: audit and timer timestamps are formatted in the machine's time zone, and the Welcome slideshow follows `Date()` and starts at slide 0. Text recognition is an optional diagnostic (`TextRecognitionDiagnosticTests`, `DERBY_VISUAL_QA_OCR=1`); no ordinary test depends on it, since results vary with the macOS version.
- Not rendered: print output (check-in sheet and ballots, covered by their own PDF tests), the camera sheet, the test pattern, alerts and confirmation sheets, Simulator-mode banner. The Restore sheet is rendered only in its empty state (no backup folder); the populated list needs a real backup folder.
- Management screens come in two sizes: 1440x900 (the window) and `-tall`, taller, so content below the fold is visible. Screens that scroll are cut off at 900.

Severity: **High** the screen cannot be used or a required element is missing; **Medium** clearly wrong but usable; **Low** cosmetic or a density difference. "Fixed" means fixed on this branch with the commit named in the history.

## Management screens

Paths are under the folder `script/visual-qa` prints. Mockups are `docs/screens/*.png`.

### Race Control

Screenshots: `admin-race-control.png`, `admin-race-control-tall.png` (mid-race), `admin-race-control-finished.png`. Mockup: `admin-race-control.png`.

| Discrepancy | Severity | Status |
|---|---|---|
| Up Next card showed only "Heat 8 of 21" and a disabled button; the mockup lists the four racers and car numbers. | Medium | Fixed: `RaceControlModel.nextLanes`, listed on the card |
| Racer names in the Current Heat lane rows wrapped onto two or three lines ("Ione / Juniperson", "No number" above a wrapped name). | Medium | Fixed: time and outcome controls narrowed, names kept to one line |
| No Projector Screen card (scene buttons, auto-show toggle) and no "Projector: Now Racing" chip. | High (planned) | Fixed: `ProjectorPanelCard`, with the window status as a line under the title; Timer & Display has a matching Projector Display card |
| The banner spans the page above both columns; the mockup puts it inside the Current Heat card. Status shows as plain text lines ("Timer connected.", backup line) instead of header chips. | Low | Not fixed |
| Lane rows have a bare lane number, no colored lane circle, no car name ("Car 12 · Sasquatch Express"), and the place is a numeral ("1") rather than "2nd". | Low | Car name fixed: Current Heat stacks number, car name and racer (`LaneCar`); the management Up Next card puts the car name under the racer with the number on the right. An unnumbered car is told apart by name. Lane circle and ordinal place not fixed |
| Completed Heats listed every lane of every heat with four buttons; the mockup is one line per heat with text links. | Low | Fixed (decision 4): one line per heat, title and status chip with Edit times, Re-run and Void links. The heat title opens its lanes (car, time, place, "Re-run car", "Swap lanes"); closed, the same facts are the title's tooltip and accessibility value (`CompletedHeatRow.summary`). Editing or swapping a heat opens it. `CompletedHeatsLayoutTests` hold a heat to one 44 px line when the card is wide; a champion heat whose title and links do not share a line puts the links under the title rather than truncating the heat number |
| Completed Heats shows times such as `3.012` and `3.086`: trailing zeros are dropped by design (`LaneTimeText`, tested). Columns do not line up. | Low | Not fixed, by design |
| Ties card (finished state) and the champion banner ("Stage Champion race · Heat 6") render as intended. | | OK |

### Roster & Check-in

Screenshots: `admin-roster.png`, `admin-roster-tall.png`. Mockup: `admin-roster.png`.

| Discrepancy | Severity | Status |
|---|---|---|
| Title "ROSTER & CHECK-IN" wrapped onto two lines because four header buttons took the width. | Medium | Fixed: print and save-as-PDF are one "Check-in sheet" menu; the title does not wrap |
| The car-number field was too narrow: its "Unassigned" placeholder was clipped ("Unassignec"). | Medium | Fixed: field widened to 180 pt |
| No camera button ("Take photo with iPhone"); only "Choose file...". | Medium (planned) | Not fixed: bead `derby-rur.4` |
| The form puts the photo block below the pickers and adds Mark ready anyway and Remove racer; the mockup has the photo at the left of the form. | Low | Not fixed |
| "Edit" is dark body text, not the orange-brown link color of the mockup. Level text such as "Mountain Lions · Open" wraps. | Low | Not fixed |
| Tiles, filters, chips and columns match the mockup and screens.md. | | OK |

### Heat Schedule

Screenshots: `admin-schedule.png`, `admin-schedule-tall.png` (mid-race), `admin-schedule-finished.png`. Mockup: `admin-schedule.png`.

| Discrepancy | Severity | Status |
|---|---|---|
| **The table did not fit a 1440 window.** The lane columns collapsed to nothing (no car numbers visible), the action buttons were pushed out of the card and the whole screen shifted left, clipping "HEAT SCHEDULE". Cause: `.frame(width: 330)` was applied to a group of three buttons and sized each one 330 pt wide. | High | Fixed: actions grouped in an `HStack`; Skip and Delete moved into a "More" menu; columns budgeted by `ScheduleColumns.laneWidth` |
| An unnumbered car shows "No num..." in a lane cell (column is about 60 pt). | Low | Not fixed |
| The mockup has Rounds and "Racers to schedule" (Official, Open) inputs; the app has neither. screens.md does not list them and says Open class cars get their own schedule. | Low | Flagged: mockup and screens.md disagree, screens.md followed |
| The Champion Race card is in the left column; the mockup puts it under the table. Done rows show disabled "Edit lanes"/"More" where the mockup shows "Re-run". | Low | Not fixed |
| The header chip reads "Seed 1"; the mockup chip reads "Every car runs every lane once". | Low | Not fixed |

### Design Judging

Screenshots: `admin-judging.png`, `admin-judging-tall.png`. Mockup: `admin-judging.png`.

| Discrepancy | Severity | Status |
|---|---|---|
| **The Race Judge picker and "Record winner directly" sat in columns off to the right of the card, reachable only by scrolling sideways, and a tie's result text ("Tie: #33 ..., #51 Zeke Marshpipe") was cut at the card edge.** A first fix still clipped the tie text (re-render showed "Marshpi"). | High | Fixed in the second pass: the grid is gone; each award is a block with its result on the title line, judges' votes in a wrapping grid and the ruling controls below. `JudgingLayoutTests` measure the narrowest layout (252 pt) against the 1064 pt card, with three judges and a long tie, and with nine judges. Re-rendered and viewed: nothing is cut |
| Results are plain bold text; the mockup shows green, orange and beige pills ("Tie · Race Judge decides", "Waiting for 2 votes"). | Low | Not fixed |
| No "Show awards on projector" button. | Medium (planned) | Not fixed: needs the public window (`derby-2m1.2`) |
| The level and body-type buttons fill orange when selected; the mockup fills navy. The Judges card lists names with Remove; the mockup shows one input per judge. | Low | Not fixed |
| Vote menus were system menus about 24 px tall. | Medium | Fixed: `TargetMenu`, a 44 px target |

### Timer & Display

Screenshots: `admin-timer.png`, `admin-timer-tall.png`. Mockup: `admin-timer.png`.

| Discrepancy | Severity | Status |
|---|---|---|
| **Clear and Save log on the dark Raw Serial Log card were navy on navy and nearly invisible.** | High | Fixed: `RosterButtonStyle.Kind.onDark` (cream) |
| No Projector Display card (display picker, show-result and photo toggles, durations, Open public screen, Show test pattern). | High (planned) | Not fixed: bead `derby-2m1.2` |
| No serial port or baud pickers; the choice is Manual entry, Simulator, Track timer (USB) (disabled). The mockup has two segments and the pickers. | Medium (planned) | Not fixed: no USB driver yet (`derby-4v7.6`) |
| The raw log is a hex dump with ISO timestamps; the mockup is a readable sample. There is no Copy log (screens.md asks for Save log instead). | Low | Not fixed |
| Lane mapping pickers and the reverse-order checkbox are small system controls. | Medium | Not fixed (see Decisions) |

### Event Settings

Screenshots: `admin-event-settings.png`, `admin-event-settings-tall.png`. Mockup: `admin-event-settings.png`.

| Discrepancy | Severity | Status |
|---|---|---|
| Layout and content follow the mockup (Branding with live preview, Race Rules, Program Levels, Welcome times) and add the screens.md sections (Race Control, Projector, Backups). The logo tile is absent when no logo is set. | | OK |
| Checkboxes and the grouping picker are small system controls; disabled rows are drawn at half opacity, which makes "Allow an Open class" and every level look unchecked-grey. | Medium | Not fixed (see Decisions) |

### Sidebar and window

Screenshot: `admin-sidebar.png` (the full-window renders cannot show it). Mockup: the left column of every `admin-*.png`.

| Discrepancy | Severity | Status |
|---|---|---|
| The sidebar is the stock system source list: system accent-blue symbols and grey selection. The mockup is a navy panel with a logo tile, an orange selected pill, white labels and a footer ("Troop TX-2456 / Mixed levels · 24 racers"). The header shows the event title only. | Medium | Not fixed (see Decisions) |
| Body text across the management screens was the system font. | Medium | Fixed: every app text font is `Theme.font` (Open Sans); `script/check-fonts` fails on a new `.system(size:)` outside SF Symbols |

### Welcome, New Event, Audit

Screenshots: `admin-welcome.png`, `sheet-create-event.png`, `sheet-restore-backup.png`, `sheet-audit-log.png`. Not drawn in the mockups.

| Discrepancy | Severity | Status |
|---|---|---|
| Welcome: New Event... and Open Event... are about 28 px tall despite `.controlSize(.large)`; the list shows full folder paths. | Low | Not fixed |
| New Event: Location defaults to Application Support as required. The synced-location warning was not triggered, so it was not seen. | | OK / not exercised |
| Restore From Backup (empty state): buttons and text field were system-styled rather than the app's 44 px styles (now fixed); the same "No backup folder is set" sentence appears twice (source row and list overlay). | Low | Not fixed |
| Audit log: rows read like command slugs ("accept-heat: 1 field changed, 4 records added or removed"). Plain and consistent with the rest. | Low | Not fixed |

## Public scenes (1920x1080)

The public window host adds `public-test-pattern.png` (1920x1080) and the scaled host shots `public-window-letterbox.png` (1280x1024, Now Racing with bars above and below) and `public-window-test-pattern-wide.png` (2560x1080, bars left and right). Bars use the scene background color.

Paths are under the folder `script/visual-qa` prints. Mockups are `docs/screens/public-*.png`.

### Welcome

Screenshots: `public-welcome.png`, `public-welcome-no-photos.png`. Mockup: `public-welcome.png`.

Matches the mockup closely: troop line, title on two lines with the orange rule, three rows with orange times ("After lunch" included), photo panel with name and car beneath. With photos the 4:3 photo is centered in the taller panel as screens.md says. With no photos the text is centered and the panel is gone, as screens.md says, where the mockup draws a "Car photo slideshow" placeholder (screens.md wins). No logo is set, so no logo tile. No discrepancies.

### Now Racing

Screenshots: `public-now-racing.png`, `public-now-racing-no-photos.png`. Mockup: `public-now-racing.png`.

| Discrepancy | Severity | Status |
|---|---|---|
| Layout, lane colors, car tiles, chip and "Heat 7 of 21" match. The chip reads RACING (filled) because the stub timer opened the gate; the mockup shows STAGED. | | OK |
| With no photo the tile is removed, not drawn as a placeholder (screens.md; the mockup draws one). | | OK |
| The "Up next" strip truncates full names ("Maren As...", "Zeke Mar...") because the invented racers have two-word names; the 56 px floor and four names in the strip leave little room. The mockup uses "Dexter F." style names. | Low | Not fixed, by design |

### Up Next

Screenshots: `public-up-next.png`, `public-up-next-no-photos.png`. Mockup: `public-up-next.png`.

| Discrepancy | Severity | Status |
|---|---|---|
| Matches the owner's layout: heading, four cards, five "coming up" rows with car-number chips. | | OK |
| With no photos each card keeps its full height with the text centered in a mostly empty card; screens.md says to let the text take the space. Full names are truncated ("Maren As..."). | Low | Not fixed |

### Heat Result

Screenshot: `public-heat-result.png`. Mockup: `public-heat-result.png`.

| Discrepancy | Severity | Status |
|---|---|---|
| No header (logo, event title, troop line) although screens.md gives every scene but Welcome one. | High | Fixed: shared `PublicSceneHeader` |
| The "WINNER" label was cut off by the bottom edge of the first row: the 112 px time numerals were taller than their layout height. | Medium | Fixed: line heights pinned; `HeatResultTimeColumn` is tested to fit the row |
| The mockup has a footer ("UP NEXT · HEAT 8 / Racers to the staging table, please"). screens.md does not mention it and the app has none. | Low | Not fixed: owner question |

### Standings

Screenshots: `public-standings.png` (after heat 6), `public-standings-final.png` (after heat 21, tie for first). Mockup: `public-standings.png`.

| Discrepancy | Severity | Status |
|---|---|---|
| No header. | High | Fixed |
| **The scene was taller than 1080:** the "STANDINGS" title was cut at the top of the screen and the third side panel ran off the bottom. Panel value text at 96 px had a taller line box than the layout constants assume. | High | Fixed: line height pinned; `testAFullStandingsPageFitsTheScreen` |
| Rank numerals are plain in the all-levels view, where the mockup colors the top three. screens.md says plain. | | OK (screens.md wins) |
| Long names truncate next to the level label ("Bram Pebb...") at the 56 px floor. | Low | Not fixed, by design |

### Podium

Screenshots: `public-podium.png` (Foxes, tie for first), `public-podium-champion.png`. Mockup: `public-podium.png`.

| Discrepancy | Severity | Status |
|---|---|---|
| No header. | High | Fixed |
| With a tie for first the two long names ran into each other ("Calla WillowmereZeke Marshpipe"). | Medium | Fixed: names fit a box narrower than the slot by a 16 px gutter each side |
| The mockup has a gold "CHAMPION" label above the winner's name; the app has none. screens.md does not mention it. | Low | Not fixed: owner question |
| The pedestals run off the bottom edge, as in the mockup. | | OK |

### Design Awards

Screenshot: `public-design-awards.png` (Adventurers, Wood Block). Mockup: `public-design-awards.png`.

| Discrepancy | Severity | Status |
|---|---|---|
| No header; the group label was a large orange title at the left. | High | Fixed: header with the group label and "DESIGN AWARDS" on the right |
| The cards were smaller than the mockup (240 px photo against about 326) and the bottom third of the screen was empty. | Medium | Fixed (decision 3): 880 x 364 cards with a 400 x 300 photo, 64 px side margins, 32 px gutters; two rows are 760 of the 872 px below the header. Re-pinned in `DesignAwardsLayoutTests`. Re-rendered and viewed: the longest title and the full names fit |
| The mockup draws a "CAR PHOTO" placeholder, first name plus initial and a two-line caption. | | screens.md wins: no placeholder, full names shrunk to 56 px then truncated, one caption line |
| The label separator is a comma ("Adventurers, Wood Block"); the mockup uses a dot. race-rules.md writes "All levels, Wood Block", so the comma stays. | | OK (docs win) |

## Defects against existing requirements (follow-up work, not fixed here)

These are not open questions: a written requirement is not met. Each needs a bead.

1. **Management controls under 44 px.** Fixed: `App/Sources/Controls` holds `TargetMenu`, `TargetPicker`, `TargetToggle`, `TargetLinkButtonStyle` and a click area for text fields; `script/check-controls` keeps raw `Menu`, `Picker` and `Toggle` out of the rest of the app, and `HitTargetGuardTests` walk the rendered screens for native controls under 44 pt.
2. **Up Next with no photos.** screens.md: "remove the tile and let the text take the space." The tile is removed but each card keeps its photo-sized height with the text centered in it, and names still truncate.
3. **Completed Heats "Re-run car"**: fixed with item 1.
4. **Welcome buttons** (New Event, Open Event, Restore): fixed with item 1; they use `RosterButtonStyle`.

## Decisions needed

1. **Sidebar chrome.** Restyle to the mockup (navy panel, orange selected pill, logo tile, troop and racer-count footer) or keep the native sidebar? Owner: design. It is the most visible difference on every management screen; screens.md only says "native SwiftUI controls styled to match".
2. **Mockup items screens.md does not mention:** the Heat Result footer ("UP NEXT · HEAT 8"), the Podium "CHAMPION" label, status chips in the Race Control header, and Rounds and Racers-to-schedule on Heat Schedule. Owner: product, to add to screens.md or drop from the mockups.
3. **Design Awards card size.** Decided: grow toward the mockup; `DesignAwardsLayoutTests` re-pinned.
4. **Completed Heats density.** Decided: one line per heat, lanes behind the heat title.
5. **Screenshots in CI.** Upload the PNGs as a CI artifact, or leave them local? Owner: whoever owns the CI setup.
