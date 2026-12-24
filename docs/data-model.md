# Data model

One event is one folder, holding a SQLite database, photos and the logo.

```
Spring 2027.derby/
  event.sqlite
  photos/<entry-id>-<token>-original.<ext>
  photos/<entry-id>-<token>-4x3.jpg
  branding/logo-<token>.png
```

Photo files are immutable. Each save writes both files under a fresh random `<token>` and never overwrites one. The original keeps its source bytes and extension. The crop is the upright (EXIF rotation applied), center-cropped 4:3 JPEG at 1200×900, with no EXIF or location metadata. An entry has one Photo row: a retake updates it to the new files and removes the old ones after the row commits. Saving a photo writes its Photo row and audit rows in one transaction; the files are staged first and removed again if it fails. Source files over 50 MB are rejected, as are images under 4×3 pixels; smaller ones than 1200×900 are upscaled, and sources over 64 million pixels are rejected.

Logo files are immutable too: each logo is a PNG of at most 10 MB and 4096×4096 pixels, copied under a fresh `<token>`, and the superseded file is removed after the row commits. `Event.logo_file` holds the path relative to the event folder and is only trusted when it resolves inside `branding/`.

Register `.derby` as a package type so Finder shows it as one file.

The default location is Application Support. Warn when a synced location (iCloud Drive, Desktop, Documents) is chosen: syncing uploads children's names and photos and can corrupt SQLite.

## Rules

- Standings, places, averages and award winners are computed, never stored.
- Times are integer microseconds. Weights are integer hundredths of an ounce.
- Rows refer to entries by id. Car number is only a label.
- Accepted runs are never deleted. Time, outcome and lane can be corrected in place; `accepted_at` is unchanged and an audit row is written. Which run counts is derived. See [counting run](#counting-run).
- Every change and its audit row are written in one transaction.

## Entities

| Entity | Fields |
|---|---|
| **Event** | title, troop_line, logo_file, date, checkin_time, racing_time, awards_time, welcome_checkin, welcome_racing, welcome_awards (plain text for the Welcome scene) |
| **Settings** | lane_count, grouping (`separate`, `mixed`), drop_slowest, weight_limit, awards_per_level, merge_body_types, merge_levels, open_class_enabled, champion_enabled, finalists_per_level, show_photos, standings_top_n (null shows all), stage_and_arm, auto_show_result, result_seconds, standings_seconds, backup_folder, camera_device, timer and display settings |
| **Level** | name, sort_order, enabled |
| **Entry** | racer_name, car_name, car_number (null until assigned; positive and unique when present), level_id (null only for Open), class (`official`, `open`), body_type (`wood`, `printed`), checked_in, weight, inspection (`none`, `passed`, `failed`), override_ready, withdrawn_at, removed_at, removed_reason |
| **Photo** | entry_id, original_file, crop_file, taken_at |
| **Heat** | stage (`main`, `runoff`, `champion`, `champion_runoff`), group_key, round (reserved, always 1), sequence, kind (`scheduled`, `one_off`), counts, status (`queued`, `staged`, `armed`, `running`, `done`, `voided`), schedule_id |
| **HeatLane** | heat_id, lane, entry_id. An empty lane is derived: the entry is withdrawn or removed, or the lane was never filled. The entry is kept so a reinstated car returns. |
| **RunOffRound** | method (`randomDraw`, `judgeChoice`), seed (set for a random draw, so the draw can be reproduced), created_at. Its tied cars are rows of `run_off_round_entry` and its run-off heats rows of `run_off_round_heat`; a heat is in at most one round. |
| **Run** | heat_id, attempt, lane, entry_id, time_us (null unless finished), outcome, source (`timer`, `manual`), accepted_at (null for a pending result) |
| **Schedule** | seed, offsets, grouping, created_at |
| **Judge** | name, sort_order |
| **Vote** | judge_id, award, level_id, body_type, entry_id. Unique on the first four. A dimension merged in Settings is stored as the explicit value `all`, never NULL, so the unique key covers every merge configuration. |
| **AwardRuling** | award, level_id, body_type, entry_id (the Race Judge's decision for any undecided award, or a recorded direct winner) |
| **DisplayState** | scene, scene parameters, manual_hold |
| **AuditEntry** | at, command, group_id, entity, entity_id, field, old, new, reason. One command is one transaction and shares one group_id across all its rows. |
| **TimerLog** | at, direction (`tx`, `rx`), bytes. A diagnostic byte log: not audited, and retained for the life of the event. |

A run-off heat has `counts` set to false. Its finish order is read only to settle the tie.

A run-off round is the stored link between a tie and its heats, and the only place a run-off's cars and heats are read from. A re-run of a run-off heat, or of one car in it, joins the same round. A round applies only while exactly its cars are still tied; otherwise it is stale and ignored, and its heats and runs stay stored. A round whose heats were all voided is abandoned, and a round whose cars all finished level leaves the tie open for another round.

A pending result is a set of Run rows with `accepted_at` null. A crash before accept does not lose it.

Awards follow the effective merged groups (`merge_levels`, `merge_body_types`), with combined labels such as "All levels" or "All body types". A vote counts only while its car still matches the award's group and class. Otherwise it is ignored and flagged.

An AwardRuling holds while its car is still eligible for the award. The Race Judge can clear it.

## Heat status

```mermaid
stateDiagram-v2
    [*] --> Queued
    Queued --> Staged: cars placed
    Staged --> Queued: unstage
    Staged --> Armed: arm timer
    Armed --> Staged: disarm or abort
    Armed --> Running: gate opens
    Running --> Staged: abort
    Running --> Done: accept
    Armed --> Done: accept timer result or typed times
    Staged --> Done: accept typed times
    Done --> Voided: void
    Voided --> Done: restore (has accepted runs)
    Voided --> Queued: restore (no accepted runs)
    Queued --> Voided: delete or skip
```

- **Next** is derived: the first Queued heat by sequence. It is not a status.
- Only one heat may be Staged, Armed or Running at a time. Staging another heat returns the current Staged heat to Queued. Nothing can be staged while a heat is Armed or Running.
- A result from the timer, or typed times, is saved as a pending result on the heat. The heat stays where it is until the operator accepts, which makes it Done. Accepting typed times is allowed from Staged, Armed or Running; accepting a timer result is from Armed or Running. A pending result that was saved before a crash or reopen can be accepted from Staged: it is saved data, not a new timer event, and new timer events are still received only while Armed or Running.
- **Re-run before acceptance:** aborts the Armed or Running heat back to Staged. Its unaccepted runs and pending results stay in the audit history and never count.
- **Discard pending:** while Staged, Armed or Running with a pending result, clears that result and leaves the status unchanged. It is illegal in any other status and when nothing is pending. A Staged heat with a pending result is re-run this way: it stays Staged, and the discarded result stays in the audit history and never counts.
- **Arming with a pending result:** a Staged heat that holds a pending result cannot be armed. Discard it or accept it first, so the next timer result is never mistaken for a duplicate.
- **Typed times** are decimal seconds, at most 999.999999, kept to the microsecond; digits past the sixth decimal are dropped. A finished lane needs a time, any other outcome needs none, and a lane with no present car takes nothing.
- **Re-run after acceptance (Done):** creates a new one-off heat. A Done heat is never reopened.
- Some timers do not report the gate opening. Then the heat stays Armed until the result arrives.
- Nothing counts until the operator accepts.
- Skipping or deleting a Queued heat makes it Voided with no accepted runs. Restoring such a heat returns it to Queued. Restoring a Voided heat that has accepted runs returns it to Done.
- Restore is unconditional. Counting runs are derived per lane, so a later replacement run simply keeps counting for its lane.
- After a crash or reopen, Armed and Running heats restore as Staged, because the timer is no longer armed. Pending results are kept.

## Counting run

The counting run for an (entry, stage, round, lane) is the latest accepted run, by `accepted_at`, in a non-voided heat with `counts` true. Older runs for the same key stay stored and are shown as replaced in history. Nothing is deleted.

- Re-running a Done heat, or one car from it, creates a new one-off heat with the same cars in the same lanes. It keeps the original stage and `counts` flag. Replacement applies only when `counts` is true, so run-off heats stay `counts` false.
- A run in a lane counts only for that lane. It never completes a different lane.
- Voiding a heat removes its runs from the choice, so the next-latest accepted run for each key counts again.
- Standings read only `stage = main` runs. Champion standings read only `champion` runs. Run-offs are never read for averages.

## Derived values

| Value | From |
|---|---|
| Entry status chip | Check-in, weight, inspection, withdrawn and removed fields |
| Place in a heat | Finished runs by time. Equal times share a place. |
| Average, rank, incomplete flag | [Scoring](race-rules.md#scoring) |
| Fastest single run | Lowest counting time in the shown group. Excludes run-offs. |
| Counting run | [Counting run](#counting-run) |
| Jumped rail count | All runs for the entry, counting or replaced |
| Award winner | AwardRuling if present, else votes |
