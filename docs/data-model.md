# Data model

One event is one folder, holding a SQLite database, photos and the logo.

```
Spring 2027.derby/
  event.sqlite
  photos/<entry-id>-original.jpg
  photos/<entry-id>-4x3.jpg
  branding/logo.<ext>
```

Register `.derby` as a package type so Finder shows it as one file.

The default location is Application Support. Warn when a synced location (iCloud Drive, Desktop, Documents) is chosen: syncing uploads children's names and photos and can corrupt SQLite.

## Rules

- Standings, places, averages and award winners are computed, never stored.
- Times are integer microseconds. Weights are integer hundredths of an ounce.
- Rows refer to entries by id. Car number is only a label.
- Accepted runs are never deleted or edited. Which run counts is derived. See [counting run](#counting-run).
- Every change and its audit row are written in one transaction.

## Entities

| Entity | Fields |
|---|---|
| **Event** | title, troop_line, logo_file, date, checkin_time, racing_time, awards_time |
| **Settings** | lane_count, grouping (`separate`, `mixed`), drop_slowest, weight_limit, awards_per_level, merge_body_types, merge_levels, open_class_enabled, champion_enabled, finalists_per_level, show_photos, standings_top_n (null shows all), stage_and_arm, auto_show_result, result_seconds, standings_seconds, backup_folder, camera_device, timer and display settings |
| **Level** | name, sort_order, enabled |
| **Entry** | racer_name, car_name, car_number (unique), level_id (null only for Open), class (`official`, `open`), body_type (`wood`, `printed`), checked_in, weight, inspection (`none`, `passed`, `failed`), override_ready, withdrawn_at, removed_at, removed_reason |
| **Photo** | entry_id, original_file, crop_file, taken_at |
| **Heat** | stage (`main`, `runoff`, `champion`, `champion_runoff`), group_key, round (reserved, always 1), sequence, kind (`scheduled`, `one_off`), counts, status (`queued`, `staged`, `armed`, `running`, `done`, `voided`), schedule_id |
| **HeatLane** | heat_id, lane, entry_id. An empty lane is derived: the entry is withdrawn or removed, or the lane was never filled. The entry is kept so a reinstated car returns. |
| **Run** | heat_id, attempt, lane, entry_id, time_us (null unless finished), outcome, source (`timer`, `manual`), accepted_at (null for a pending result) |
| **Schedule** | seed, offsets, grouping, created_at |
| **Judge** | name, sort_order |
| **Vote** | judge_id, award, level_id, body_type, entry_id. Unique on the first four. level_id or body_type is null when merged in Settings. |
| **AwardRuling** | award, level_id, body_type, entry_id (the Race Judge's decision for any undecided award, or a recorded direct winner) |
| **DisplayState** | scene, scene parameters, manual_hold |
| **AuditEntry** | at, command, group_id, entity, entity_id, field, old, new, reason. One command is one transaction and shares one group_id across all its rows. |
| **TimerLog** | at, direction (`tx`, `rx`), bytes |

A run-off heat has `counts` set to false. Its finish order is read only to settle the tie.

A pending result is a set of Run rows with `accepted_at` null. A crash before accept does not lose it.

A vote counts only while its car still matches the award's level, body type and class. Otherwise it is ignored and flagged.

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
    Armed --> Done: accept typed times
    Done --> Voided: void
    Voided --> Done: restore
    Queued --> Voided: delete or skip
```

- **Next** is derived: the first Queued heat by sequence. It is not a status.
- At most one heat is Staged, Armed or Running at a time. Staging another heat returns the current Staged heat to Queued. Nothing can be staged while a heat is Armed or Running.
- A result from the timer, or typed times, is saved as a pending result on the heat. The heat stays where it is until the operator accepts, which makes it Done. A discarded pending result returns the heat to Staged. Typed times can also be accepted from Staged.
- Some timers do not report the gate opening. Then the heat stays Armed until the result arrives.
- Nothing counts until the operator accepts.
- Restore from Voided is allowed only if no later accepted run replaced the heat's counting runs. Otherwise the later run stays counting.
- After a crash or reopen, Armed and Running heats restore as Staged, because the timer is no longer armed. Pending results are kept.
- Re-running never reopens a Done heat. See [counting run](#counting-run).

## Counting run

The counting run for an (entry, stage, round, lane) is the latest accepted run, by `accepted_at`, in a non-voided heat that counts. Older runs for the same key stay stored and are shown as replaced in history. Nothing is flagged or deleted.

- Re-running a whole heat, or one car, creates a new one-off counting heat with the same cars in the same lanes. The old run is never edited.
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
