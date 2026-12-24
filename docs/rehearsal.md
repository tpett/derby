# Rehearsal

Milestone 11 in [build-plan.md](build-plan.md): 24 cars, the real projector and track, with deliberate mistakes and corrections. This page is the kit: a generated event of invented racers, and a script of mistakes with what the app must do and how to tell it did.

The second-Mac backup drill is its own page: [restore-drill.md](restore-drill.md).

## The rehearsal event

A command-line tool writes a new event package with 24 invented racers. It is not a menu item: the app has no way to create demo data, so a real event cannot get any by accident. The tool refuses a path that already exists, and the engine call underneath refuses an event that already has cars.

```
script/rehearsal-kit ~/Derby-Rehearsal/Rehearsal.derby        # seed 2027
script/rehearsal-kit ~/Derby-Rehearsal/Rehearsal.derby 99     # another seed, another racers
```

A relative folder is taken from where you run the command, and missing parent folders are created. Running it again on the same path fails with `alreadyExists` and changes nothing; no argument prints the usage. Then File > Open Event in the app. Keep the folder out of iCloud Drive, Desktop and Documents; the tool warns if you do not.

The same seed always gives the same racers, car names, numbers and weights. Names, car names and numbers are invented. No photos are made: the Welcome slideshow shows none, and the photo flow is rehearsed with a photo of any toy car, never a child.

The event title is "Rehearsal Derby" and the troop line "Invented racers only", so the projector never shows it as a real event. Settings are the defaults: 4 lanes, levels mixed, drop slowest, Open class on. The schedule is not built; building it is part of the rehearsal.

### What the 24 cars are

The cars are registered and checked in through the same engine commands the Roster screen uses: `addEntry`, `assignNumbers`, then `saveCheckIn`.

| Cars | Situation | Chip on Roster |
|---|---|---|
| 16 | Official, weighed 4.50 to 4.99 oz, passed. One of them arrived at the desk with no number | Ready |
| 1 | Official, typed weight `5.009`, passed. Truncated to 5.00 | Ready |
| 3 | Open class, weighed and passed. Two have no level | Ready |
| 1 | Failed inspection and was moved to Open class, keeping its level | Failed inspection |
| 1 | Weighed over the limit (5.01 to 5.25 oz), passed | Over limit |
| 1 | Weighed, not inspected | Needs inspection |
| 1 | Registered, did not come | Not here |

Three cars were registered without a number and numbered by Assign numbers (lowest unused number from 1). One more arrived at check-in with no number and stays unnumbered, so Assign numbers has work to do. Every one of the five levels has at least three Official cars.

Build schedule leaves out the over-limit, not-inspected and not-here cars and says so. It makes 21 heats: 17 Official cars on one mixed group, and the 4 Open cars (the failed car is present, and an Open car only needs to be present). These counts are asserted by `RehearsalEventTests` and `RehearsalRosterTests`.

## Running the script

Two people: the operator, and an observer who reads each step, watches, and ticks the pass line. Set up a real timer if there is one; the typed-time path works with none. Do the steps in this order so each one has the state it needs. Mark a step passed only when its Pass line was seen.

Behavior below comes from the spec ([race-rules.md](race-rules.md), [product.md](product.md), [data-model.md](data-model.md), [timer-integration.md](timer-integration.md), [screens.md](screens.md)) and was checked against the merged engine and screens. The tests named under "Backed by" prove the engine half; the screen half is what the observer is looking for.

Names of buttons are the ones in the app: Roster & Check-in, Heat Schedule and Race Control.

### Before racing

#### 1. Wrong weight

1. Roster & Check-in. Select a Ready car. Type `5.01` in Weight and Save.
2. Select the same car again and correct the weight to `4.98`. Save.
3. Select the Ready car with the `5.009` weight. Confirm its chip.
4. Type `5..0` in Weight on any car.

Expect:
- Step 1: the "Over limit" chip shows at once, and Save still works. The car is no longer Ready. The audit log has a `weight` row with the reason "over limit".
- Step 2: the chip returns to "Ready". The audit log has both weight changes, old and new, in order.
- Step 3: the weight reads 5.00 and the chip is "Ready": digits past the second decimal are dropped, never rounded.
- Step 4: the form says "Enter a weight such as 4.96." and nothing is saved.
- Before the schedule is built, an over-limit car is listed by Build schedule as left out. The app has no control to let it race anyway: the engine can record an override with a reason, but no screen reaches it.

Pass: each chip as above; the audit shows the over-limit reason; step 4 leaves the stored weight unchanged.

Backed by: `EngineSaveCheckInTests.savingAnOverLimitWeightLogsTheOverrideOnTheWeightRow`, `EngineRosterCheckInTests.reweighingARecordedCarLogsOldAndNewWeight`, `atOrUnderTheLimitLogsNoOverride` (5.00, 5.009, 4.99), `unparseableWeightIsRefusedAndWritesNothing`; [race-rules.md](race-rules.md#check-in).

#### 2. Duplicate number

1. Roster & Check-in. Edit any numbered car and give it another car's number, including an Open car's.
2. Do the same while adding a new racer.
3. Press Assign numbers.
4. Edit the car that was unnumbered and clear its number box after it has one.

Expect:
- Steps 1 and 2: refused with "Choose a car number that no other car uses." Nothing changes, and no audit row is written. The rule holds across Official and Open, and for a removed car's number.
- Step 3: the unnumbered car gets the lowest number no car uses, starting from 1, with one audit row for it. Cars that already have a number are untouched. Pressing it again does nothing.
- Step 4: refused. A number cannot be cleared once assigned.
- A car's number is only a label: numbering a car after the schedule is built changes no heat.

Pass: no two cars share a number at any point; the audit log shows only the one assignment.

Backed by: `EngineRosterAddEditTests.aDuplicateNumberIsRefusedAcrossClasses`, `editingARemovedCarStillRefusesADuplicateNumber`, `EngineRosterNumbersTests` (`assigningFillsUnusedNumbersFromOneInEntryOrder`, `aNumberedCarCannotBeEditedBackToUnnumbered`), `EngineScheduleBuildTests.anUnnumberedCarIsScheduledLikeAnyOther`; [screens.md](screens.md#roster--check-in).

### Racing

Build the schedule on Heat Schedule first, then race from Race Control. Race a few heats cleanly so there are accepted runs to correct.

#### 3. Jumped rail

1. Stage a heat. In one lane set the outcome to "Jumped rail", and give the others times.
2. Take the prompt's "Re-run heat". On a later jump, try "Keep result as is" once and see nothing change.
3. In the re-run, accept every car with a time.
4. In a later heat, make the same car jump again.
5. Take the prompt, then look at the Roster.
6. Set a car to "Disabled" in another heat.

Expect:
- Step 2: the prompt reads "Lane N, #X: jumped rail. Re-run the heat with the same cars in the same lanes?" Before acceptance, the same heat goes back to Staged and the jumped result is dropped; it stays in the audit history. After acceptance, a new one-off heat is queued with the same cars, lanes, stage and counts flag.
- Step 3: the jumped run is replaced once the re-run is accepted, and the first jump no longer prompts. Jumps are counted per car across every run, including ones dropped before acceptance.
- Step 4: the prompt now reads "second jumped rail. Remove the car and re-run the other cars?" The button is "Remove car and re-run the others", or "Remove car" if no other car was in the heat.
- Step 5: the car is Removed with the reason "Second jumped rail in heat N". Its runs and heat lanes are kept; it leaves the rankings. A one-off heat holds the other cars in their original lanes.
- Step 6: the prompt is "Disabled. Remove the car from racing?" with only that choice, and the result stays in place.
- Every prompt can be refused with "Keep result as is": the Race Judge decides.

Pass: each prompt is the one above; confirming writes one audited change; refusing writes nothing.

Backed by: `EngineCorrectionsPromptTests` (`aFirstJumpedRailBeforeAcceptanceOffersToDiscardAndRetryTheSameHeat`, `aFirstJumpedRailAfterAcceptanceBuildsAOneOffRerunAndKeepsTheJumpedRun`, `onceTheRerunIsAcceptedTheReplacedJumpedRailNoLongerPrompts`, `aSecondJumpedRailOffersToRemoveTheCarAndRerunTheOthers`, `aJumpedRailThatWasRetriedBeforeAcceptanceStillCountsTowardsTheSecond`, `aDisabledCarOffersRemovalOnlyAndLeavesTheResultInPlace`), `EngineCorrectionsJumpHistoryTests`; [race-rules.md](race-rules.md#outcomes).

#### 4. No result timeout

**Blocked in the app today.** The steps need a timer that reports the gate opening and then stays silent. The serial driver is not enabled in the app, and the simulator timer has no fault controls (no way to withhold a result), so nobody can run steps 1 to 3 and 5. Step 4 can be run now with no timer. Until a real driver or simulator fault controls exist, the rest is covered only by the automated engine tests named under "Backed by". Run the whole item once the real timer works (bead 10.x).

1. Stage and arm a heat. Open the gate, and let no result arrive for 30 seconds.
2. Press "Keep waiting".
3. Let it run past the timeout again, then press "Enter by hand" and accept typed times.
4. On another heat with no timer, or a timer that never reports the gate, wait a minute.
5. On another heat, let the prompt appear and then let the result arrive.

Expect:
- Step 1: nothing before 30 seconds. At 30 seconds after the gate opens, the banner reads "No result from the timer" with Keep waiting, Enter by hand and Re-run heat. The heat stays Running.
- Step 2: the banner clears and asks again after another timeout.
- Step 3: typed times accept normally.
- Step 4: no prompt ever appears. Enter by hand and Re-run heat are still on the screen.
- Step 5: the late result clears the prompt and shows as the heat's pending result for review.
- The timeout is Settings > Race Control; it starts only on the gate report, never on arming.

Pass: the prompt time matches the setting; Running never changes by itself.

Automated engine coverage (not a runnable drill): `EngineTimerTimeoutTests` (`theOfferAppearsThirtySecondsAfterTheGateOpensAndTheHeatDoesNotChange`, `armingAloneNeverStartsTheTimeout`, `aTimerThatNeverReportsTheGateGetsNoPrompt`, `keepWaitingClearsTheOfferAndAsksAgainAfterAnotherTimeout`, `aResultAfterTheOfferClearsIt`); [timer-integration.md](timer-integration.md#behavior).

#### 5. Timer unplug

**Blocked in the app today.** There is no enabled USB driver to unplug and the simulator timer has no disconnect control, so this cannot be run on a screen yet. The engine behavior is covered by the automated tests under "Backed by"; run the steps when the real driver lands.

1. Stage a heat and arm it. Pull the USB cable.
2. Look at Race Control, Timer & Display, and try Arm gate on a different staged heat.
3. Type the times and accept, or press Re-run heat.
4. Plug the cable back in and wait.

Expect:
- Step 1: the heat does not change status. Race Control shows "Timer disconnected" and the banner says "The timer is disconnected. Type the times or re-run the heat." Timer & Display says it is retrying.
- The engine retries every 2 seconds on its own. Arm gate is disabled with the tooltip "The timer is disconnected. It reconnects on its own."
- Step 3: typed times accept, and no data is lost. Re-run heat on an Armed or Running heat sends it back to Staged; the dropped result stays in the audit history.
- Step 4: the connection returns on its own, with no restart, and Arm gate is enabled again.

Pass: no accepted run changed; the heat never moved by itself; the timer reconnected without a restart.

Automated engine coverage (not a runnable drill): `EngineTimerConnectionTests` (`aDisconnectIsShownAndRetriedEveryTwoSeconds`, `theHeatIsUntouchedWhileTheTimerIsGone`, `aSimulatedDropMidRaceIsRetriedAndTheHeatIsUnchanged`); [timer-integration.md](timer-integration.md#behavior).

#### 6. Withdrawn car

1. With heats still queued, Roster: select a car that is in them and press "Withdraw racer".
2. Look at Heat Schedule and Race Control for its upcoming heats. Race one.
3. Select the car and press "Reinstate racer".
4. If it missed heats while out, use Heat Schedule > Make-up heats with its number.

Expect:
- Step 2: the car shows struck through in its later heats on the schedule, and each of those heats races with an empty lane. Its runs are kept; it leaves the rankings and is not counted in the roster tiles.
- Step 3: the lanes in queued heats fill again, because each heat kept the car. Reinstating does not add make-up heats.
- Step 4: one counting one-off heat per lane it still has no counting run for. Asking again makes nothing more, and a car already covered needs none.

Pass: no accepted run was changed; the car races each lane once in the end.

Backed by: `EngineRosterStatusTests.reinstatingKeepsTheCarsHeatLanes`, `EngineCorrectionsRosterTests` (`withdrawingAndRemovingKeepTheHeatLanesAndRuns`, `reinstatingRefillsTheLanesOfTheCarsQueuedHeats`, `reinstatingCanMakeUpTheLanesItMissedWhileOut`), `EngineScheduleMakeUpTests.askingAgainMakesNothingMore`; [race-rules.md](race-rules.md#grouping).

#### 7. Void and re-run

1. Accept a heat. Completed heats: "Void".
2. Look at the standings for its cars. Press "Restore".
3. Accept another heat and press "Re-run" on it. Race the new heat. Before accepting it, look at the standings.
4. Accept a third heat and press "Re-run car" for one car.
5. Void a heat, then make make-up heats for its cars on Heat Schedule.

Expect:
- Step 1: the heat reads Voided. Its runs are kept and stop counting. The run leaves the cars' standings: a car without a counting run in every lane shows the average of its finished runs so far.
- Step 2: Restore returns it to Done, always allowed, and the runs count again.
- Step 3: Re-run on a Done heat builds a new one-off heat with the same cars in the same lanes, the same stage and counts flag, as the next heat. Until its result is accepted the old runs still count. After acceptance, only the newer run counts for each lane; the older one stays in history.
- Step 4: a one-off heat with only that car, in the same lane.
- Step 5: counting, queued one-off heats for each lane they lack a counting run in.
- Re-run does not need a confirmation except on a Done heat.

Pass: a car never has more than one counting run in a lane; each void, restore and re-run changes the standings as described.

Backed by: `EngineCorrectionsVoidRestoreTests` (`voidingADoneHeatKeepsItsRunsButStopsThemCounting`, `restoringAHeatWithAcceptedRunsReturnsItToDone`, `voidingAReplacementBringsBackTheEarlierRun`), `EngineCorrectionsRerunTests` (`rerunningADoneHeatBuildsAOneOffWithTheSameCarsInTheSameLanes`, `untilTheReplacementIsAcceptedTheOldRunsStillCount`, `rerunningOneCarKeepsOnlyThatCarInItsLane`); [product.md](product.md#corrections).

#### 8. Run-off

1. Make two cars in one level tie for a podium place. Both must be active cars with an accepted run in every lane (4 heats each on 4 lanes), and every other car in that level must have finished slower or have runs missing. Then edit each car's four accepted times (Completed heats > Edit times) to 3.0000, 3.0100, 3.0200 and 3.0300 in any lane order. Drop slowest removes 3.0300, so both score (3.0000 + 3.0100 + 3.0200) / 3 = 3.0100 and tie for place 1. A tie needs every lane run; a car with a lane missing is ranked after the complete ones and its tie is not listed.
2. Look for "TIES TO RACE OFF" on Race Control. Press "Build run-off".
3. Stage and race the run-off heat. Give the two cars different times.
4. Repeat from step 1 with a new tie, and give the run-off cars the same times.
5. With a run-off built but not raced, edit a time to break the tie.

Expect:
- Step 2: the card reads "<level>: tied for place N" with the cars. A tie that decides no podium place is not listed. The run-off is queued as the next heat (several heats if more cars are tied than there are lanes) and does not count toward standings. The lane draw is random and logged with its seed.
- Step 3: the faster car takes the better place. The cars' averages and the fastest single run do not change. A DNF or jumped rail loses to any finisher.
- Step 4: the tie is listed again with "Raced and still tied. Build another run-off."
- Step 5: the run-off no longer applies; its heats and runs stay stored, and the new tie, if any, needs its own.
- More tied cars than lanes: the run-off is several heats, ordered by run-off time once all are accepted.

Pass: the tied cars share a place until the run-off settles them; the audit row for the run-off gives the draw seed.

Backed by: `EngineRunOffsListTests.aTieForAnAwardPlaceIsListedForEveryLaneCount`, `EngineRunOffsBuildTests` (`aDrawBuildsOneRunOffHeatThatIsTheLoggedPlan`, `theDrawIsPersistedAndAuditedWithItsSeed`), `EngineRunOffsRoundTests` (`anAcceptedRunOffSettlesTheTieAndLeavesTheList`, `aRunOffThatTiesIsRacedAgainUntilItSettles`, `aRunOffNeverChangesTheMainAverages`, `aCorrectionThatBreaksTheTieMakesTheRunOffStaleButKeepsItsHeats`); [race-rules.md](race-rules.md#ties). The Race Judge's own lane choice is in the engine (`judgeChoice`) but has no button; Build run-off always draws.

#### 9. Corrections after the fact

1. Completed heats: "Edit times" on a heat two heats old. Change one time and Save times.
2. Change a finished lane to DNF, then back to a time.
3. "Swap lanes" on a Done heat, with two cars.
4. Roster: change a racer's name and car name, then change a car's level.
5. Look at the audit log.

Expect:
- Step 1: the time changes in place; the run keeps its row and its accepted time. Standings and the tie list update at once. The audit rows hold the value before and after.
- Step 2: an outcome other than a time clears the time, and both changes are audited.
- Step 3: each run moves to the car that was really in the lane. A car left with two runs in one lane and none in another is flagged "<car> needs a make-up run in <lane>. Add a counting heat for it?", with "Add make-up heat" and "Not now". The duplicate counts only for the lane it ran in. A swap on a heat that has not raced, which would leave a car short of a lane, asks first ("Swap anyway" or "Go back").
- Step 4: the names change everywhere. A level change keeps every run, and the car gets make-up heats for the lanes it still needs in its new group. Design votes under the old group are ignored and flagged.
- Nothing interrupts a heat in progress.

Pass: no accepted run is deleted; every edit has an audit row with before and after; a changed time moves the standings.

Backed by: `EngineCorrectionsEditRunTests` (`aTimeIsEditedInPlaceAndKeepsItsAcceptanceTime`, `theAuditRowsHoldTheValuesBeforeAndAfter`, `theCountingRunFollowsTheEdit`), `EngineCorrectionsSwapTests` (`afterARunEachTimeMovesToTheCarThatWasReallyInTheLane`, `aDuplicatedLaneIsFlaggedAndTheMakeUpIsOfferedNotCreated`), `EngineCorrectionsGroupChangeTests.changingLevelMakesUpTheLanesStillNeededInTheNewGroup`; [product.md](product.md#corrections).

#### 10. Force-quit mid-heat

Do it three times: with a heat Staged and nothing else, with a heat Armed, and with a timer result received but not yet accepted. Force Quit the app (Option-Command-Escape), or `kill -9` it. Reopen the event with Open Recent.

Expect:
- An Armed or Running heat comes back Staged, because the timer is no longer armed. Arm it again.
- A timer result already received comes back as the heat's pending result, and can be accepted from Staged.
- Times typed but not accepted are gone: type them again. (A typed result with a jumped rail or Disabled lane is saved so its prompt can come back.)
- Every accepted run, heat and audit row is intact. Reopening with an Armed or Running heat writes one audit row, "restore-interrupted-heat", however the app ended. Reopening with only a Staged heat, or none in play, writes none.
- The scene and settings come back as they were.

Pass: accepted runs before and after the quit are identical; the interrupted heat can be raced to acceptance.

Backed by: `EngineRaceLoopRecoveryTests` (`anArmedOrRunningHeatComesBackStagedWithItsPendingResultKept`, `theRestoreIsOneAuditedCommandAndANormalReopenWritesNothing`, `aRecoveredHeatAcceptsItsSavedResultFromStaged`), the force-quit steps of `EngineAcceptanceScript.raceThroughForceQuit`; [data-model.md](data-model.md#heat-status).

### Backups

#### 11. Backup restore

Run the full [restore drill](restore-drill.md). In the rehearsal, do the short form on the race laptop: after a few accepted heats, restore the newest backup to a new folder, open it, and compare the standings with the original.

Expect: the restored event shows every heat accepted up to the backup, with the same standings, audit history and photos. The backup is a point in time, so anything after it is missing, and a heat accepted after the newest backup is the one to look for.

Pass: see the drill's pass criteria.

Backed by: `BackupSnapshotTests.restoreRebuildsAnEventWithItsPhotosWithoutTheSource`, `EngineAcceptanceScript.raceExhibitionThenRestoreBackup`.

## Record

After the run, write down for each item: pass or fail, what the screen did that the page did not say, and what the observer would change. Anything that fails or surprises is a bug against the app or this page.
