# Screens

Seven public scenes and six management screens. Each entry links its image and its static HTML.

Shared behavior is described once, at the top of each half.

---

## Public scenes

Read-only, 1920×1080, no controls, no scrolling.

**Header.** Logo, main title, troop line on the left. Scene name on the right. Welcome has no header.

**Photos.** Cropped 4:3 everywhere except Up Next, where the owner laid the photo out to fill the top of the card (560×231). There, crop the 4:3 image to fill. If a car has no photo, or photos are off, remove the tile and let the text take the space. The audience never sees a placeholder.

**Long text.** Shrink racer names to 70%, then truncate with an ellipsis. Truncate car names.

**Scene changes.**

- Staging a heat shows Now Racing.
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

- Left: the next heat as four cards. Right: car numbers for the five heats after it.
- Fewer than five left: show what remains.
- **The owner arranged this layout by hand. Match it.**

### Standings

![Standings](screens/public-standings.png)
[HTML](screens/html/public-standings.html)

- Rank, car, racer, level, average, best run. No photos, to fit ten rows.
- Shows one level, the Open class, the champion race, or "All levels".
- With mixed heats, the automatic view is "All levels". With separate levels, it is the level that just raced.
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
- Three steps by default. "Reveal" on Race Control shows third, second, then first.
- Fewer than three ranked cars: show only those steps.
- If an unresolved tie affects the podium, warn the operator before showing it.

### Design Awards

![Design Awards](screens/public-design-awards.png)
[HTML](screens/html/public-design-awards.html)

- One level and body type at a time, four awards.
- Only decided awards appear. Undecided ones are left out and the operator is warned first.
- Space and the arrow keys on the laptop move between groups, skipping empty ones.

---

## Management screens

One window with a shared sidebar. Usable from 1024 px wide; panels stack as it narrows. Controls are at least 44 px tall. Use native SwiftUI controls styled to match, not web look-alikes.

Buttons whose action cannot run now are disabled, with the reason in a tooltip.

**Not drawn, but required:** the audit log list, a create/open event screen, the test pattern, and printed check-in sheets and ballots. Keep each plain and consistent with these screens.

### Race Control

![Race Control](screens/admin-race-control.png)
[HTML](screens/html/admin-race-control.html)

The operator spends the day here.

**Current heat**

- The banner says what is needed now: stage, arm, waiting, review the result, or a warning.
- Each lane has racer, car, live place, editable time and outcome. Editing a time recomputes places at once.
- **Accept result** is enabled when every car has a time or an unfinished outcome. Return triggers it when no field has focus.
- **Re-run heat** asks for confirmation only on a Done heat.
- **Swap lanes** picks two lanes.
- "Jumped rail" and "Disabled" bring up the prompts in [race-rules.md](race-rules.md#outcomes).

**Projector screen**

- One button per scene, current one filled. Standings, Podium and Design Awards open a small menu to choose the group.
- "Auto-show result after accepting" is the same setting as in Timer & Display.

**Up next**

- **Stage heat 8 & arm gate** does both steps. With no timer connected it reads "Stage heat 8". Disabled until the current heat is accepted.

**Completed heats**

- Newest first. Edit times, Re-run, Void (or Restore). Also re-run a single car.
- Unresolved ties appear above this list with "Build run-off".

**Keys:** Return accepts, ⌘R re-runs, ⌘N stages the next heat, ⌘1 to ⌘7 pick scenes.

### Roster & Check-in

![Roster](screens/admin-roster.png)
[HTML](screens/html/admin-roster.html)

- Tiles count registered, checked in, passed weigh-in and still to arrive. Withdrawn cars are not counted.
- Selecting a row, or typing a car number and pressing Return, loads the racer into the form.
- The form works in check-in order: number, name, photo, weight, inspection. Saving marks the car present.
- Over the limit shows the "Over limit" chip at once. Saving is still allowed.
- Failing inspection offers "Move to Open class".
- "Take photo with iPhone" opens the live preview in a sheet. See [architecture.md](architecture.md#car-photos).
- Program level is optional when class is Open.
- **Lock roster & build schedule** lists cars that are not Ready and will be left out, then asks to continue.
- Add filters for level and class to the ones drawn. Rows sort by any column.
- Also needed: "Print check-in sheet" and "Assign numbers", which fills in unused numbers from 1.

### Heat Schedule

![Heat Schedule](screens/admin-schedule.png)
[HTML](screens/html/admin-schedule.html)

- Heat grouping is the same setting as in Event Settings.
- Total heats updates as settings change, before regenerating.
- Regenerate confirms how many heats it will replace and how many it keeps.
- One-off heat: enter a car number per lane; blank lanes are allowed. The racer's name appears once the number matches. "Count toward standings" is off by default.
- With separate levels, the table has a heading per level and levels can be reordered. Drag a queued heat to move it.
- "Edit lanes" on a queued heat warns if a car would miss a lane or repeat one.
- **Build champion race** is disabled until every level is settled. The tooltip says what is outstanding.

### Design Judging

![Design Judging](screens/admin-judging.png)
[HTML](screens/html/admin-judging.html)

- Pick a level and body type, then enter each judge's ballot. Each level button shows a check when all its awards are decided.
- Result shows the winner and votes, a tie with a Race Judge picker, or how many votes are missing.
- Rules are in [race-rules.md](race-rules.md#design-awards).
- "Print ballots" makes one sheet per judge per level and body type, listing eligible cars.
- Removing a judge who has voted asks first and deletes those votes.

### Timer & Display

![Timer and Display](screens/admin-timer.png)
[HTML](screens/html/admin-timer.html)

- Switching timers is blocked while a heat is Armed or Running.
- "Test connection" opens the port and reports what arrives within 5 seconds.
- Lane mapping uses each sensor once. Choosing one already in use swaps the two.
- "Reverse lane order on screen" changes only the order of rows on Now Racing.
- The raw log shows the latest 500 lines. Everything is stored. "Clear" clears the view, not the stored log. Add "Save log".
- Simulator mode shows a "SIMULATOR" label on every management screen, so it is never mistaken for the real thing.
- Test pattern: a border at the screen edges, 5% margins, the lane colors and sample text.

### Event Settings

![Event Settings](screens/admin-event-settings.png)
[HTML](screens/html/admin-event-settings.html)

- **Branding:** main title, troop line, logo and a live preview. Rules in [branding.md](branding.md). Add the optional light-background logo here.
- **Race rules:** grouping, weight limit, awards per level, drop slowest, Open class, champion race.
- Changing scoring after racing starts asks for confirmation, because standings will change.
- Turning off the Open class is blocked while it has cars.
- A level with cars cannot be turned off.
- **Welcome screen times** are plain text, so "after lunch" is allowed.
- Changes save when a field loses focus.
