# Restore drill: a second Mac

The risk: the laptop fails during the event ([build-plan.md](build-plan.md#risks)). The answer is to open the latest backup on another Mac that has the app installed. Run this drill once at rehearsal, with the real backup drive, so nobody learns the steps on race day. Allow 30 minutes and two Macs: A (the race laptop) and B (the spare).

## Before the drill can pass

Two things in the app, as merged when this page was written, decide whether the drill can pass. Check both first; a failure here is a finding, not a drill failure to work around.

1. **Backups must actually be written.** The engine and store have the whole mechanism (a snapshot after every accepted heat, and one every 5 minutes), and Event Settings stores a destination folder. Nothing in the app yet starts it: `RaceEngine.backUpOnAcceptance` is not called anywhere in the app, and no 5-minute timer runs. If the destination folder stays empty after accepting heats (step 2 below), the drill stops there.
2. **There is no Restore button.** A backup opens as an event in the engine (`EventStore.open(backup:)`, `BackupSnapshot.restore(to:)`), but the app only has Open Event for an event folder. Step 5 builds that folder by hand with `cp`, as `restore(to:)` does, and is an interim recipe: another change is adding a Restore From Backup flow, after which the drill should use it and step 5 goes away. Do not use Open Event on a snapshot folder: the app would write into the backup (journal files, and any schema upgrade) and its photos would not resolve.

## What a backup holds

The destination folder (Event Settings > Backups) looks like this:

```
<destination>/
  snapshots/backup-<20-digit time>.derby/
    event.sqlite            consistent copy of the database, one file
    derby-backup.json       format marker
  assets/photos/            every photo any snapshot refers to, copied once
  assets/branding/          every logo any snapshot refers to
```

Snapshots are named by their time, zero-padded, so the newest sorts last. A snapshot has no photos of its own; it shares `assets/`.

**What to copy to Mac B:** the whole destination folder. Never the live event folder, and never `event.sqlite-wal` or `event.sqlite-shm` from Mac A: a copy of a live database can be torn. Photos are the reason to copy `assets/`: without them the restored event has names and no pictures.

Retention thins old snapshots to the newest 10, then one per 15 minutes for two hours, then one per hour; the newest is never removed.

## Steps

1. **Set up on Mac A.** Open the rehearsal event ([rehearsal.md](rehearsal.md)). In Event Settings > Backups, choose a folder on an external drive. The app warns if it is on the laptop's own disk, and the drill needs the drive. Take a photo for two cars (a toy car, never a child) so photos are in the test.
2. **Race and record.** Accept at least 6 heats. Edit one accepted time. Then accept one more heat, so the newest snapshot is taken after the edit. Note the number of accepted heats, one level's standings (screenshot), and the edited time. Look at `snapshots/` on the drive: a new `backup-….derby` folder should appear within seconds of each accept. Write down the name of the newest one, and wait for it before going on.
3. **Take the drive.** Eject it in Finder. Quit the app on Mac A, or leave it; the drill must work with Mac A switched off.
4. **Prepare Mac B.** The app installed, macOS 14 or later, the date and time correct. Plug in the drive. Do not copy anything from Mac A's disk.
5. **Restore the newest snapshot to a new folder (interim recipe).** A real Restore From Backup flow is being added to the app; until it lands, build the folder by hand. In Terminal on Mac B, with `BACKUP` set to the destination folder on the drive. The script refuses an existing target, stops at the first failure, and only moves the finished folder into place:

   ```
   set -euo pipefail
   BACKUP=/Volumes/DerbyBackup/Derby
   TARGET="$HOME/Derby-Restored/Spring 2027.derby"
   NEWEST=$(ls -d "$BACKUP"/snapshots/backup-*.derby | sort | tail -1)
   [ -n "$NEWEST" ] && [ -f "$NEWEST/event.sqlite" ] || { echo "no snapshot found"; exit 1; }
   [ ! -e "$TARGET" ] || { echo "$TARGET already exists"; exit 1; }
   TMP="$TARGET.restoring"
   [ ! -e "$TMP" ] || { echo "$TMP already exists"; exit 1; }
   shasum -a 256 "$NEWEST/event.sqlite"
   mkdir -p "$TMP/photos" "$TMP/branding"
   cp "$NEWEST/event.sqlite" "$TMP/"
   cp -R "$BACKUP/assets/photos/." "$TMP/photos/"
   cp -R "$BACKUP/assets/branding/." "$TMP/branding/"
   mv "$TMP" "$TARGET"
   ```

   Check that the snapshot named is the one you wrote down in step 2. Folders whose names start with `.staging-` are a backup that was cut short; the `backup-*` pattern skips them. If the script stops, delete `$TARGET.restoring` before trying again. Use a folder outside iCloud Drive, Desktop and Documents.
6. **Open it.** In the app on Mac B: File > Open Event, choose `Spring 2027.derby`.
7. **Check it** against the table below.
8. **Race on.** Stage the next heat, type its times, and accept. Then run `shasum -a 256 "$NEWEST/event.sqlite"` again.

## Expected results

| Check | Expected |
|---|---|
| Open | No error. Title, troop line and logo are Mac A's. Recent events lists the restored folder |
| Roster | All 24 cars, with the same numbers, weights and chips. The photos from step 1 show |
| Heat Schedule | The same heats in the same order and statuses as Mac A at the time of the newest snapshot |
| Standings | The same as the screenshot, for every heat accepted before the newest snapshot |
| Edited time | Still the edited value; the audit log shows the value before and after it |
| Audit log | The whole history up to the snapshot, in groups |
| A heat that was in play | Comes back Staged, with one audit row "restore-interrupted-heat". An armed timer is never carried across |
| Timer | Not connected. Lane mapping and the no-result timeout travel with the event; attach the timer and test the connection again |
| Backups | The destination folder in Settings is Mac A's path: it may not exist on Mac B. Choose a folder on Mac B and confirm a backup appears after the next accepted heat |
| Racing on | A heat stages, accepts and shows on the projector window as normal |
| The backup itself | The `shasum` in step 8 matches the one in step 5: the snapshot was never opened in place |

A backup is a point in time. Anything accepted after the newest snapshot is not in it, so the drill ends with the operator knowing which heats to re-enter. With the 5-minute backup and one after each accepted heat, that should be at most the heat in play.

## Pass criteria

All of these:

- Mac B opens the restored event with no error and no help from Mac A.
- Every heat accepted before the newest snapshot is present, with unchanged times, outcomes and standings.
- The corrected time, the audit history and the photos came across.
- The snapshot on the drive is byte-identical afterward.
- Mac B accepts a new heat and writes its own backup.
- The whole thing took under 15 minutes from plugging in the drive to the next heat staged.

## Failure messages

| What you see | Meaning |
|---|---|
| "... was created by a newer version of Derby. Update the app to open it." | Mac B's app is older than the one that wrote the backup. Install the same or a newer build. Nothing was written |
| "... is not a Derby event folder." | The folder has no `event.sqlite`: the copy in step 5 went to the wrong place |
| Names but no photos | `assets/photos` was not copied, or went into the wrong folder |
| `snapshots/` is empty | Backups are not being written; see the first section |

## Version compatibility

- **macOS.** 14 or later on both Macs.
- **Schema.** An event is opened at the app's own schema and older events are upgraded in place when opened, one way. The migrations today are `v1`, `car-number-nullable`, `welcome-times-text`, `entry-discarded-jumped-rails` and `run-off-rounds`. An event with a migration the app does not know is refused with the message above, and nothing is written. So Mac B must run the same build as Mac A, or a newer one. After opening with a newer build, keep the original snapshot as it is: the restored folder was upgraded and an older app cannot open it.
- **Snapshot format.** The `derby-backup.json` marker is format 1. The manual restore does not read it, but the store lists only folders that carry it, so a folder renamed or edited by hand is not a snapshot.
- **Fonts and assets.** Bundled with the app. Nothing to install on Mac B.
- **Machine-local settings stay behind:** the selected serial port, the camera, the chosen display and the list of recent events are Mac A's. Set them up again.
- **The clock.** Snapshots are named by the time they were made and the newest is the latest time. Check Mac B's date before racing on, or its new backups may sort before the old ones.
