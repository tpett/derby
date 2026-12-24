# Race rules

How the app applies the 2026–2027 National Worthy Derby Standards. Items marked (default) are choices the national rules leave open; see [decisions.md](decisions.md).

## Classes

| Field | Values | Used for |
|---|---|---|
| Program level | Foxes, Hawks, Mountain Lions, Navigators, Adventurers | Speed ranking and awards. Required for Official cars, optional for Open. |
| Class | Official, Open | Open holds siblings, adults and cars that failed inspection. Moving a car to Open after heats exist keeps its runs and ranks it in Open once it has a counting run in every lane. Make-up heats fill the rest. |
| Body type | Wood Block, 3D-Printed/CNC | Design awards only. A block carved by CNC counts as 3D-Printed. Both types race together. |

## Check-in

A car is **Ready** when it is present, has a weight at or under the limit, and passed inspection.

Weight is truncated to two decimals. 5.009 becomes 5.00 and passes; 5.01 fails. Store hundredths of an ounce as an integer, parsed from the typed text and not through floating point.

An Official car must be Ready to be scheduled. An Open car only needs to be present. The operator can override either, and the override is logged.

The mockup status chips are: Not here, Needs weigh-in, Over limit, Ready. Also needed: Needs inspection, Failed inspection, Withdrawn, Removed.

## Schedule

Every car runs once in every lane. There is one round.

For a group of N cars on L lanes, let M = max(N, L). Shuffle the cars into positions 0 to N−1. Heat h (0 to M−1) puts position (h + offset[k]) mod M in lane k. Positions N and above are empty lanes. This gives M heats.

Offsets are distinct and start at 0. Choose the set that minimizes, in order:

1. the most times any two cars meet
2. the number of times a car runs in two heats in a row
3. the offsets themselves, compared left to right

Trying every combination is fast enough. Expected results on 4 lanes:

| Cars | Heats | Offsets | Most meetings of one pair | Back-to-back runs |
|---|---|---|---|---|
| 1 | 4 | 0, 1, 2, 3 | 0 | 3 |
| 3 | 4 | 0, 1, 2, 3 | 4 | 9 |
| 4 | 4 | 0, 1, 2, 3 | 4 | 12 |
| 5 | 5 | 0, 1, 2, 3 | 3 | 12 |
| 8 | 8 | 0, 1, 3, 5 | 2 | 7 |
| 10 | 10 | 0, 2, 4, 7 | 2 | 0 |
| 13 | 13 | 0, 1, 3, 9 | 1 | 12 |
| 16 | 16 | 0, 2, 5, 12 | 1 | 0 |
| 24 | 24 | 0, 2, 5, 9 | 1 | 0 |

A back-to-back run is a car in heats h and h+1 of the same group. The count excludes wrap-around from the last heat to the first, and never crosses a group boundary.

Save the shuffle seed with the schedule so it can be reproduced.

### Grouping

| Setting | Groups |
|---|---|
| Each level races separately | One group per level, raced in the order the operator sets |
| Mix levels, rank by level | All Official cars form one group. Rankings are still per level. |

Open cars are always their own group and run after the Official groups (default). The Open class is built from the start: Open cars schedule, rank and show like any group.

Grouping and lane count are locked after the first accepted heat. Until then, Build schedule can be run again.

After the lock:

- A late arrival gets counting make-up heats, one-off heats with the car in each lane it needs.
- A withdrawn or removed car leaves an empty lane in its later heats. Reinstating it fills the lane again, because the heat keeps the entry.
- Scheduled heats are never rebuilt once any run is accepted.

## Outcomes

| Outcome | Has a time | Meaning |
|---|---|---|
| Finished | Yes | Normal |
| DNF | No | Did not reach the finish, or the timer gave no time |
| Jumped rail | No | Left its lane |
| Disabled | No | Broke and could not be repaired in one minute |

- **First jumped rail:** the app prompts to re-run the whole heat with the same lineup: before acceptance, the same heat is retried; after acceptance, a new one-off heat with the same stage and counts flag is created. The jumped run stays in history and is replaced once the re-run is accepted.
- **Second jumped rail by the same car:** the app prompts to remove the car. The other cars are re-run in a new one-off heat in the same lanes, with the same stage and counts flag as the original.
- **Disabled:** the app prompts to remove the car.

These are prompts. The Race Judge can choose otherwise. Jumped rails are counted per car across all runs, including replaced ones.

## Scoring

A car's counting runs are the latest accepted run for each lane in heats that count and are not voided, with `stage = main`. See [counting run](data-model.md#counting-run).

1. Wait until the car has a counting run in every lane.
2. Drop one run: an unfinished run if there is one, otherwise the slowest.
3. If any unfinished run remains, the car is **incomplete**.
4. Otherwise average the remaining times.

| Runs | Result |
|---|---|
| 3.0412, 3.0544, 3.0391, 3.1002 | Drop 3.1002. Average **3.0449** |
| 3.0500, 3.0600, DNF, 3.0700 | Drop the DNF. Average **3.0600** |
| 3.0500, DNF, DNF, 3.0700 | **Incomplete** |

If "Drop each car's slowest run" is off, average all runs. Any unfinished run then makes the car incomplete.

On a 2-lane track, dropping one run leaves a single time. That is allowed; show a note when the lane count is set.

Store times as integer microseconds. Compute the average exactly, round half up to 4 decimals, then compare.

### Ranking

- Lowest average first, within each level.
- Incomplete cars come after all complete cars, ordered by most finished runs and then by average of those runs.
- Withdrawn and removed cars are not ranked.
- Tied cars share a place, and the next place is skipped: 1, 2, 2, 4.

**While racing continues,** a car without all its runs shows the average of its finished runs so far, with nothing dropped. The standings header says how many heats are done. A car with no finished run is listed last with a dash.

"All levels" is a view for the audience. No award comes from it.

### Ties

A tie needs a run-off only if it affects an award place. The app lists those ties and offers to build the heat.

- One race. Finish order settles the places.
- Lanes are assigned by a random draw, which is logged, or by the Race Judge's choice.
- A DNF, jumped rail or disabled car loses to any finisher. Two such cars stay tied.
- Run-off times never enter the average or "fastest single run". Main standings read only `stage = main` runs.
- If the run-off itself ties, race it again.
- If more cars tie than there are lanes, run them in several heats and order them by run-off time.
- A run-off applies only while the same cars are still tied. If a correction changes the tie, the run-off is stale and ignored.

## Champion race

Enabled in Event Settings. Building it asks for confirmation when a level is unsettled (unfinished, voided or tied) and lets the Race Judge override. The app never blocks it.

- Takes the top 1, 2 or 3 of each level (default 1). A level with fewer ranked cars sends what it has.
- Before building, the app shows the actual finalist count and warns when fewer levels have cars, giving a small final (for example two cars).
- Uses the same rotation, scoring and tie rules, as one group with fresh times.
- Has its own standings and a top-three podium titled "Champion race".
- Five finalists on four lanes is five heats.
- Building again asks for confirmation. It deletes unraced champion heats and voids raced ones, keeping their runs; voided heats leave the champion standings. It is never blocked, except while a champion heat is staged, armed or running.
- A finalist later corrected to Open leaves the champion standings and run-offs. If a correction changes who should be a finalist, the app warns and changes nothing.

## Design awards

For each effective group, one per level and body type unless merged in Settings: Most Creative, Most Patriotic, Most Realistic, Most Trail Life-Like. With all five levels that is up to 40 awards at full size, fewer when merged.

- At least three judges. The app warns below three and does not block.
- Each judge casts one vote per award, for a car in that award's group.
- The award is decided when every judge has voted and one car has the most votes.
- Any undecided award, whether tied or missing a judge's vote, can be decided by the Race Judge. The ruling is recorded.
- The operator can record a winner directly, without entering votes.
- Settings can merge body types and/or levels. With both merged there are four awards in total. Awards follow the effective merged groups and carry combined labels, such as "All levels, Wood Block". A merged award draws from every car in the merged cells.
- A vote for a car that no longer belongs to the award's effective group or class is ignored and flagged.
- If only one car is eligible, it still needs votes. If none are, the award is hidden.
- An Official car that is Withdrawn or Removed from racing can still win a design award. An Open car cannot (default).

## Build rules the app does not check

Inspectors work from the national document. The app records only weight and pass/fail. For the operator's reference, the maximum size is 2¾ in wide, 7 in long and 6 in high. A 6-inch car may not clear the timer, so check the track before race day.
