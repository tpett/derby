# Screens

Seven public scenes and six management screens. Each entry links its image and its static HTML.

Shared behavior is described once, at the top of each half.

---

## Public scenes

Read-only, 1920×1080, no controls, no scrolling.

**Header.** Logo, main title, troop line on the left. Scene name on the right. Welcome has no header.

**Photos.** Cropped 4:3 everywhere except Up Next, where the owner laid the photo out to fill the top of the card (560×231). There, crop the 4:3 image to fill. If a car has no photo, or photos are off, remove the tile and let the text take the space. The audience never sees a placeholder.

**Long text.** Shrink racer names to 70%, but never below 56 px, then truncate with an ellipsis. Truncate car names. No label is smaller than 24 px; where a mockup draws one smaller (the "CAR" label on Now Racing is 20 px), use 24 px.

**Scene changes.**

- Staging a heat shows Now Racing. Unstaging a heat returns to the previous scene.
- Accepting shows Heat Result (20 s), then Standings (15 s), then Up Next. Both times are settings.
- If the next heat is staged during that sequence, go to Now Racing at once.
- If "Auto-show result" is off, accepting changes nothing.
- A scene the operator picks stays until the next heat is staged or accepted.
- Use a short cross-fade. Skip it when Reduce Motion is on.

### Welcome

![Welcome](screens/public-welcome.png)
[HTML](screens/html/public-welcome.html)

- Before racing, during breaks, or when chosen.
- Shows title, troop line, three times and a slideshow of car photos.
- Slideshow: 6 seconds each, in random order, with racer and car name under the photo. The panel is taller than 4:3, so fit the photo to the width and center it.
- A time left empty hides its row. With no photos, hide the panel and center the text.

### Now Racing

![Now Racing](screens/public-now-racing.png)
[HTML](screens/html/public-now-racing.html)

- One row per lane: lane number, car number, photo, racer, car name, level (or "Open").
- Chip on the right: STAGED, then READY when armed, then RACING when the gate opens. If the timer does not report the gate, READY stays.
- Never shows times. After the timer reports, the chip reads FINISHED until the operator accepts.
- An empty lane keeps its row, dimmed, with "Empty lane".
- The bottom strip names the next heat's racers. After the last heat it reads "Last heat".
- "Heat 7 of 24" counts scheduled heats in this stage. A run-off reads "Run-off". Champion heats read "Champion race · Heat 2 of 5".

### Heat Result

![Heat Result](screens/public-heat-result.png)
[HTML](screens/html/public-heat-result.html)

- Rows in finish order: place, lane, photo, racer, car, time to 4 decimals, gap to first.
- First place has a gold border and "Winner". Ties share a place.
- Unfinished cars come last, with "DNF" for the time and no place number. Use "DNF" for every unfinished outcome; do not announce the reason.
- If the operator corrects the heat while it is on screen, it updates in place.

### Up Next

![Up Next](screens/public-up-next.png)
[HTML](screens/html/public-up-next.html)

- Left: the next heat as one card per lane (four on a 4-lane track; the count follows the lane count setting). Right: car numbers for the five heats after it.
- Fewer than five left: show what remains.
- **The owner arranged this layout by hand. Match it.**

### Standings

![Standings](screens/public-standings.png)
[HTML](screens/html/public-standings.html)

- Rank, car, racer, level, average, best run. No photos, to fit ten rows.
- Shows one level, the Open class, the champion race, or "All levels".
- With mixed heats, the automatic view is "All levels". With separate levels, it is the level that just raced.
- A "Top N only" setting limits the public view to the first N ranks (default: all). Management views always show everyone.
- More than ten cars: page every 8 seconds. In the automatic sequence, stay for one full pass even if that is longer than the setting.
- The level label is hidden when only one level is shown.
- Incomplete cars show "Incomplete" for the average once their runs are done.
- Side panels: fastest single run, heats complete, racers in the field, all for the group shown.
- Rank colors are for places 1 to 3. In the "All levels" view use plain numbers, because no award comes from it. The mockup shows them colored; follow this text.

### Podium

![Podium](screens/public-podium.png)
[HTML](screens/html/public-podium.html)

- The operator picks a level, the Open class or the champion race.
- Heading: "Hawks · Champions". The champion race reads "Champion race · Champions".
- One step per award place, 1 to 3 as set by awards per level (default 3). "Reveal" on Race Control shows them last place first.
- Fewer than three ranked cars: show only those steps.
- If an unresolved tie affects the podium, warn the operator before showing it.

### Design Awards

![Design Awards](screens/public-design-awards.png)
[HTML](screens/html/public-design-awards.html)

- One award group at a time, four awards. A group is a level and body type, or the merged group when merge levels or merge body types is on, with a combined label.
- Only decided awards appear. Undecided ones are left out and the operator is warned first.
- Space and the arrow keys on the laptop move between groups, skipping empty ones.

---

## Management screens

One window with a shared sidebar, laid out for 1440 px wide. Controls are at least 44 px tall. Use native SwiftUI controls styled to match, not web look-alikes. Narrower layouts are deferred.

Buttons whose action cannot run now are disabled, with the reason in a tooltip.

**Not drawn, but required:** the audit log list, a create/open event screen, the test pattern, and printed check-in sheets and ballots. Keep each plain and consistent with these screens. The create/open screen defaults the event folder to Application Support and warns when a synced location (iCloud Drive, Desktop or Documents) is chosen.

### Race Control

![Race Control](screens/admin-race-control.png)
[HTML](screens/html/admin-race-control.html)

The operator spends the day here.

**Current heat**

- The banner says what is needed now: stage, arm, waiting, review the result, or a warning.
- Heat states are Queued, Staged, Armed, Running, Done and Voided. The chip shows STAGED once placed, then ARMED and RUNNING.
- Each lane has racer, car, live place, editable time and outcome. Editing a time recomputes places at once.
- **Accept result** is enabled when every car has a time or an unfinished outcome. Return triggers it when no field has focus.
- **Re-run heat** before acceptance aborts an Armed or Running heat back to Staged; its unaccepted results stay in audit history and do not count. On a Staged heat with a pending result it discards that result and the heat stays Staged. After Done, it builds a new one-off heat (same stage and counts flag). Only one heat is Staged, Armed or Running at a time. Confirms only on a Done heat.
- Typed times can be accepted from Staged, Armed or Running.
- **Swap lanes** picks two lanes. After a run it flags the affected cars "needs make-up lane" and offers a counting one-off heat.
- **Force end** ends a Running heat early through the adapter. Disabled if the driver does not support it.
- **Unstage** returns a Staged heat to Queued. **Disarm** returns an Armed heat to Staged.
- When the timer reports the gate and no result comes within the timeout (30 s by default), the banner offers keep waiting, enter by hand, or re-run. With a timer that never reports the gate, there is no automatic prompt; "Enter by hand" and "Re-run" are always available.
- "Jumped rail" and "Disabled" bring up the prompts in [race-rules.md](race-rules.md#outcomes).

**Projector screen**

- One button per scene, current one filled. Standings, Podium and Design Awards open a small menu to choose the group.
- "Auto-show result after accepting" is the same setting as in Timer & Display.

**Up next**

- **Stage heat 8** places the heat. **Arm gate** is a separate button once it is staged. Disabled until the current heat is accepted.
- A setting, "Stage and arm in one step" (default off), combines them into **Stage heat 8 & arm gate**. With no timer connected only staging applies.

**Completed heats**

- Newest first. Edit times, Re-run, Void (or Restore). Re-running a single car builds a one-off heat with that car in the same lane, keeping the original stage and counts flag. Restoring a Voided heat is always allowed; a later replacement run keeps counting for its lane.
- Unresolved ties appear above this list with "Build run-off".

**Keys:** Return accepts while no time field has focus, ⌘R re-runs, ⌘N stages the next heat, ⌘1 to ⌘7 pick scenes. The six sidebar screens use ⌥⌘1 to ⌥⌘6. New Event is ⌥⌘N on every screen.

### Roster & Check-in

![Roster](screens/admin-roster.png)
[HTML](screens/html/admin-roster.html)

- Tiles count registered, checked in, passed weigh-in and still to arrive. Passed weigh-in means checked in with a weight at or under the limit. Withdrawn cars are not counted.
- Selecting a row, or typing a car number and pressing Return, loads the racer into the form.
- The form works in check-in order: number, name, photo, weight, inspection. Saving marks the car present.
- Over the limit shows the "Over limit" chip at once. Saving is still allowed.
- Failing inspection offers "Move to Open class".
- "Take photo" opens the live preview in a sheet, with a camera picker (built-in, USB or iPhone). See [architecture.md](architecture.md#car-photos).
- Program level is optional when class is Open.
- **Build schedule** lists cars that are not Ready and will be left out, then asks to continue.
- Add filters for level and class to the ones drawn.
- Also needed: "Print check-in sheet" (Command-P from any screen except Design Judging, also "Save sheet as PDF") and "Assign numbers", which fills in unused numbers from 1.
- The check-in sheet is black and white on US Letter: event title (no logo), then one row per car by car number, unnumbered last, with columns No., Racer, Car, Level, a Here box and a Weight line to fill in by hand, and "Page x of y" on every page. Withdrawn and removed cars are left off, because the sheet lists cars expected to check in. An empty roster prints one page saying so.

### Heat Schedule

![Heat Schedule](screens/admin-schedule.png)
[HTML](screens/html/admin-schedule.html)

- Heat grouping is the same setting as in Event Settings.
- Total heats updates as settings change, before the schedule is built.
- **Build schedule** (and rebuild) is available until the first heat is accepted. After that, grouping and lane count are locked. Late arrivals and cars needing a lane get counting make-up heats; withdrawn cars leave empty lanes.
- One-off heat: enter a car number per lane; blank lanes are allowed. The racer's name appears once the number matches. "Count toward standings" is off by default. A Queued heat can be deleted (Voided) if it was a mistake.
- With separate levels, the table has a heading per level and levels can be reordered with move up and move down buttons.
- "Edit lanes" on a queued heat warns if a car would miss a lane or repeat one.
- **Build champion race** is never blocked. If any level is unsettled, it lists what is outstanding and asks to confirm.
- Open class cars get their own schedule, built the same way.

### Design Judging

![Design Judging](screens/admin-judging.png)
[HTML](screens/html/admin-judging.html)

- Pick an award group, then enter each judge's ballot. Groups follow the merge levels and merge body types settings, with combined labels and eligible-car lists. Each level button shows a check when all its awards are decided.
- Result shows the winner and votes, a tie with a Race Judge picker, or how many votes are missing. The Race Judge may rule on any undecided award, not only ties.
- "Record winner directly" sets an award's winner without entering ballots.
- Votes for a car whose level, body type or class has since changed are ignored and flagged.
- Rules are in [race-rules.md](race-rules.md#design-awards).
- "Print ballots" (also Command-P on this screen) makes one sheet per judge per award group, listing the group's eligible cars. It is disabled until there is a judge and at least one award. Each sheet is black and white on US Letter: event title (no logo), the judge's name, the group label and a blank box per car under each of the group's four award titles, with "Page x of y". Cars are by car number, unnumbered last. Withdrawn and removed Official cars stay listed, because they can still win. A group with many cars continues on further sheets for the same judge.
- Removing a judge who has voted asks first and deletes those votes.

### Timer & Display

![Timer and Display](screens/admin-timer.png)
[HTML](screens/html/admin-timer.html)

- Switching timers is blocked while a heat is Armed or Running.
- "Test connection" opens the port and reports what arrives within 5 seconds.
- "Test run" arms the timer with no heat and shows raw lane times as they arrive, to check the lane mapping. Nothing is saved to a heat.
- Lane mapping uses each sensor once. Choosing one already in use swaps the two.
- "Reverse lane order on screen" changes only the order of rows on Now Racing.
- The raw log shows the latest 500 lines. Everything is stored. "Clear" clears the view, not the stored log. Add "Save log", which writes the whole stored log, not just the view, to a text file.
- "Timer profile" names the profile this event reads the timer with and opens the Timer Lab (Shift-Command-L). The Lab captures, pastes or opens timer bytes, shows them as hex and text, and tests them against a built-in or custom profile: lane times, a line-by-line outcome, and the first failing line with its column. Custom profiles are edited with a message under each invalid field, and can be duplicated, saved, deleted, imported and exported as files. "Use for this event" stores the profile in the event and is blocked, with the reason, while a heat is Armed or Running. Live capture is disabled, with the reason, while a timer is attached or there is no USB driver. Details in [timer-integration.md](timer-integration.md#timer-profiles).
- Simulator mode shows a "SIMULATOR" label on every management screen, so it is never mistaken for the real thing.
- Test pattern: a border at the screen edges, 5% margins, the lane colors and sample text, and the display's name, size in points and pixels, scale, and how much the scenes are scaled.

### Event Settings

![Event Settings](screens/admin-event-settings.png)
[HTML](screens/html/admin-event-settings.html)

- **Branding:** main title, troop line, logo and a live preview. Rules in [branding.md](branding.md).
- **Race rules:** grouping, weight limit, awards per level, drop slowest, Open class, champion race, design awards (merge body types, merge levels).
- **Race Control:** timeout before the no-result prompt, "Stage and arm in one step".
- **Projector:** public standings "Top N only".
- **Backups:** destination folder (for example an external volume), with a warning if it is on the laptop's own disk. A status line shows the last backup time or the failure, and "Back up now" (also File > Back Up Now, Shift-Command-U) writes one at once. It is disabled, with the reason, until a usable folder is set; a folder inside the event folder is refused. The same status line sits under the Race Control title.
- Changing scoring after racing starts asks for confirmation, because standings will change.
- Turning off the Open class is blocked while it has cars.
- A level with cars cannot be turned off.
- **Welcome screen times** are plain text, so "after lunch" is allowed.
- Changes save when a field loses focus.
