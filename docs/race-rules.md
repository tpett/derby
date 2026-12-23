# Race rules

How the app applies the 2026–2027 National Worthy Derby Standards. Items marked (default) are choices the national rules leave open; see [decisions.md](decisions.md).

## Classes

| Field | Values | Used for |
|---|---|---|
| Program level | Foxes, Hawks, Mountain Lions, Navigators, Adventurers | Speed ranking and awards. Required for Official cars, optional for Open. |
| Class | Official, Open | Open holds siblings, adults and cars that failed inspection |
| Body type | Wood Block, 3D-Printed/CNC | Design awards only. A block carved by CNC counts as 3D-Printed. Both types race together. |

## Check-in

A car is **Ready** when it is present, has a weight at or under the limit, and passed inspection.

Weight is truncated to two decimals. 5.009 becomes 5.00 and passes; 5.01 fails. Store hundredths of an ounce as an integer, parsed from the typed text and not through floating point.

An Official car must be Ready to be scheduled. An Open car only needs to be present. The operator can override either, and the override is logged.

The mockup status chips are: Not here, Needs weigh-in, Over limit, Ready. Also needed: Needs inspection, Failed inspection, Withdrawn, Removed.

## Schedule

Every car runs once in every lane per round. The default is one round.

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

Save the shuffle seed with the schedule so it can be reproduced.

### Grouping

| Setting | Groups |
|---|---|
| Each level races separately | One group per level, raced in the order the operator sets |
| Mix levels, rank by level | All Official cars form one group. Rankings are still per level. |

Open cars are always their own group and run after the Official groups (default).

Changing the grouping or regenerating rebuilds only heats that have not run. Cars that already have some runs keep them: the new heats cover only the lanes each car still needs. The rotation formula does not apply to that leftover set, so fill it greedily: no car twice in one heat, each car in a lane it still needs, and as few heats as practical.

## Outcomes

| Outcome | Has a time | Meaning |
|---|---|---|
| Finished | Yes | Normal |
| DNF | No | Did not reach the finish, or the timer gave no time |
| Jumped rail | No | Left its lane |
| Disabled | No | Broke and could not be repaired in one minute |

- **First jumped rail:** the app prompts to re-run the whole heat. The attempt is kept in history and marked superseded.
- **Second jumped rail by the same car:** the app prompts to remove the car. The rest of the heat is re-run without it.
- **Disabled:** the app prompts to remove the car.

These are prompts. The Race Judge can choose otherwise. Jumped rails are counted per car across all attempts, including superseded ones.

## Scoring

A car's counting runs are its accepted, current runs in heats that count and are not voided.

1. Wait until the car has a counting run in every lane.
2. Drop one run per round: an unfinished run if there is one, otherwise the slowest.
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
- Run-off times never enter the average or "fastest single run".
- If the run-off itself ties, race it again.
- If more cars tie than there are lanes, run them in several heats and order them by run-off time.

## Champion race

Enabled in Event Settings. It can be built once every level with cars has finished and has no unresolved tie that affects who qualifies.

- Takes the top 1, 2 or 3 of each level (default 1). A level with fewer ranked cars sends what it has.
- Uses the same rotation, scoring and tie rules, as one group with fresh times.
- Has its own standings and a top-three podium titled "Champion race".
- Five finalists on four lanes is five heats.

## Design awards

For each level and each body type: Most Creative, Most Patriotic, Most Realistic, Most Trail Life-Like. With all five levels that is up to 40 awards.

- At least three judges. The app warns below three and does not block.
- Each judge casts one vote per award, for a car in that level and body type.
- The award is decided when every judge has voted and one car has the most votes.
- A tie for the most votes goes to the Race Judge, whose pick is recorded.
- If only one car is eligible, it still needs votes. If none are, the award is hidden.
- An Official car that is Withdrawn or Removed from racing can still win a design award. An Open car cannot (default).

## Build rules the app does not check

Inspectors work from the national document. The app records only weight and pass/fail. For the operator's reference, the maximum size is 2¾ in wide, 7 in long and 6 in high. A 6-inch car may not clear the timer, so check the track before race day.
