# Restore drill: a second Mac

The risk: the laptop fails during the event ([build-plan.md](build-plan.md#risks)). The answer is to open the latest backup on another Mac that has the app installed. Run this drill once at rehearsal, with the real backup drive, so nobody learns the steps on race day. Allow 30 minutes and two Macs: A (the race laptop) and B (the spare).

## Before the drill can pass

One thing in the app, as merged when this page was written, decides whether the drill can pass. Check it first; a failure here is a finding, not a drill failure to work around.

1. **Backups must actually be written.** The engine and store have the whole mechanism (a snapshot after every accepted heat, and one every 5 minutes), and Event Settings stores a destination folder. Nothing in the app yet starts it: `RaceEngine.backUpOnAcceptance` is not called anywhere in the app, and no 5-minute timer runs. If the destination folder stays empty after accepting heats (step 2 below), the drill stops there.

Restoring uses File > Restore From Backup… (also on the Welcome screen, shortcut ⌥⌘R). Never use Open Event on a snapshot folder: the app would write into the backup (journal files, and any schema upgrade) and its photos would not resolve.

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
5. **Restore the newest snapshot.** In the app on Mac B, choose File > Restore From Backup…, then Choose Backup Folder… and pick the destination folder on the drive (the folder that contains `snapshots/`). The list shows each snapshot's time, size and event title, newest first; select the one you wrote down in step 2. Leave the default name or type one, and keep the location outside iCloud Drive, Desktop and Documents (the app asks you to confirm those before copying anything). Restore. Snapshots that cannot be restored (made by a newer app, damaged, or missing a photo file) stay in the list and can be selected, but Restore is disabled and the reason is shown. The list only reads titles and file presence, so deeper damage in a listed snapshot is found only when you restore: the restore runs a full integrity check first and stops with "damaged", having written nothing. Before restoring, run `shasum -a 256` on the snapshot's `event.sqlite` and note it. The restore never writes into the drive, and refuses a name that already exists or a location inside the backup folder, and a disk that cannot rename folders safely (restore to the Mac's own disk instead). There is no manual copy fallback.
6. **It opens.** The restored event opens in the app when the copy finishes. Cancel stops the copy and publishes nothing.
7. **Check it** against the table below.
8. **Race on.** Stage the next heat, type its times, and accept. Then run `shasum -a 256` on the snapshot's `event.sqlite` again.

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
| The backup itself | The `shasum` in step 8 matches the one noted in step 5: the snapshot was never opened in place |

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
| "This backup was made by a newer version of Derby." | Mac B's app is older than the one that wrote the backup. Install the same or a newer build, or pick an older backup. Nothing was written |
| "This backup is damaged and cannot be read." | The snapshot failed the integrity check, or has leftover journal files. Pick an older backup. Nothing was written |
| "The file ... is missing from the backup folder." | A photo or logo is not in the drive's `assets/` folder. Copy the whole destination folder, or pick another backup |
| "... already exists" / "inside the backup folder" | Choose another name or a location outside the backup folder |
| "That location cannot safely receive a restored event" | The disk cannot rename folders atomically. Restore to the Mac's own disk |
| `snapshots/` is empty | Backups are not being written; see the first section |

## Version compatibility

- **macOS.** 14 or later on both Macs.
- **Schema.** An event is opened at the app's own schema and older events are upgraded in place when opened, one way. The migrations today are `v1`, `car-number-nullable`, `welcome-times-text`, `entry-discarded-jumped-rails` and `run-off-rounds`. An event with a migration the app does not know is refused with the message above, and nothing is written. So Mac B must run the same build as Mac A, or a newer one. After opening with a newer build, keep the original snapshot as it is: the restored folder was upgraded and an older app cannot open it.
- **Snapshot format.** The `derby-backup.json` marker is format 1. The store lists only folders that carry it, so a folder renamed or edited by hand is not a snapshot.
- **Fonts and assets.** Bundled with the app. Nothing to install on Mac B.
- **Machine-local settings stay behind:** the selected serial port, the camera, the chosen display and the list of recent events are Mac A's. Set them up again.
- **The clock.** Snapshots are named by the time they were made and the newest is the latest time. Check Mac B's date before racing on, or its new backups may sort before the old ones.
