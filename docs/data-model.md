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

## Rules

- Standings, places, averages and award winners are computed, never stored.
- Times are integer microseconds. Weights are integer hundredths of an ounce.
- Rows refer to entries by id. Car number is only a label.
- Accepted runs are never deleted, only superseded.
- Every change and its audit row are written in one transaction.

## Entities

| Entity | Fields |
|---|---|
| **Event** | title, troop_line, logo_file, logo_light_file, date, checkin_time, racing_time, awards_time |
| **Settings** | lane_count, rounds, grouping (`separate`, `mixed`), drop_slowest, weight_limit, awards_per_level, open_class_enabled, champion_enabled, finalists_per_level, show_photos, auto_show_result, result_seconds, standings_seconds, timer and display settings |
| **Level** | name, sort_order, enabled |
| **Entry** | racer_name, car_name, car_number (unique), level_id (null only for Open), class (`official`, `open`), body_type (`wood`, `printed`), checked_in, weight, inspection (`none`, `passed`, `failed`), override_ready, withdrawn_at, removed_at, removed_reason |
| **Photo** | entry_id, original_file, crop_file, taken_at |
| **Heat** | stage (`main`, `runoff`, `champion`, `champion_runoff`), group_key, round, sequence, kind (`scheduled`, `one_off`), counts, status, schedule_id |
| **HeatLane** | heat_id, lane, entry_id (null for an empty lane) |
| **Run** | heat_id, attempt, lane, entry_id, time_us (null unless finished), outcome, source (`timer`, `manual`), accepted_at, superseded_at |
| **Schedule** | seed, offsets, grouping, created_at |
| **Judge** | name, sort_order |
| **Vote** | judge_id, award, level_id, body_type, entry_id. Unique on the first four. |
| **AwardRuling** | award, level_id, body_type, entry_id (the Race Judge's tie-break) |
| **DisplayState** | scene, scene parameters, manual_hold |
| **AuditEntry** | at, entity, entity_id, field, old, new, reason |
| **TimerLog** | at, direction (`tx`, `rx`), bytes |

A run-off heat has `counts` set to false. Its finish order is read only to settle the tie.

An unaccepted timer result is saved as a pending result on the heat, so a crash before accept does not lose it.

An AwardRuling applies only while its votes are still tied and its car is still among the tied cars.

## Heat status

```mermaid
stateDiagram-v2
    [*] --> Queued
    Queued --> Next
    Next --> Staged: cars placed
    Staged --> Armed: arm timer
    Armed --> Running: gate opens
    Armed --> AwaitingAccept: result or manual entry
    Running --> AwaitingAccept: result, timeout or manual entry
    Staged --> AwaitingAccept: manual entry
    AwaitingAccept --> Staged: re-run
    AwaitingAccept --> Done: accept
    Done --> Staged: re-run
    Done --> Voided: void
    Voided --> Done: restore
```

- At most one heat is Next, Staged, Armed, Running or Awaiting accept at a time. Re-running a Done heat first returns the current heat to Queued, and is not allowed while a heat is Armed or Running.
- Some timers do not report the gate opening. Then the heat goes from Armed straight to Awaiting accept.
- Nothing counts until the operator accepts.

## Derived values

| Value | From |
|---|---|
| Entry status chip | Check-in, weight, inspection, withdrawn and removed fields |
| Place in a heat | Finished runs by time. Equal times share a place. |
| Average, rank, incomplete flag | [Scoring](race-rules.md#scoring) |
| Fastest single run | Lowest counting time in the shown group. Excludes run-offs. |
| Jumped rail count | All attempts for the entry |
| Award winner | Votes, then AwardRuling |
