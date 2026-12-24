struct HelpTopic: Equatable {
    let title: String
    let steps: [String]
}

enum HelpContent {
    private static let stage = RaceControlCommand.stageNext.chordHint
    private static let rerun = RaceControlCommand.rerun.chordHint
    private static let backUp = AppShortcut.backUpNow.chord.hint
    private static let restore = AppShortcut.restoreBackup.chord.hint
    private static let publicScreen = AppShortcut.openPublicScreen.chord.hint
    private static let chooseFolder = AppShortcut.backupFolderChoose.chord.hint
    private static let print = AppShortcut.print.chord.hint

    static let topics: [HelpTopic] = [
        HelpTopic(
            title: "Race day, step by step",
            steps: [
                "Create or open the event from the File menu, then set the title, levels and grouping in Event Settings.",
                "Roster & Check-in: add racers, weigh and inspect each car and take its photo. \(MenuPaths.printCheckIn) (\(print)) prints the check-in sheet.",
                "Heat Schedule: build the schedule. Grouping and lane count lock after the first accepted heat.",
                "Race Control: stage the next heat (\(stage)), press Arm gate when the cars are in place, then check the times and press Accept result (Return). \(MenuPaths.openPublicScreen) (\(publicScreen)) shows the audience display.",
                "Race Control lists ties that affect an award under Ties to race off: press Build run-off. Build the champion race on Heat Schedule, then show the podiums from the Projector menu.",
            ]),
        HelpTopic(
            title: "Racing without the timer",
            steps: [
                "Arm gate is disabled when Manual entry is chosen in Timer & Display, and while the timer is disconnected (it reconnects on its own). You can still race.",
                "On Race Control press Enter by hand and type each lane's time in seconds. Set a lane's outcome to DNF, Jumped rail or Disabled instead if it has no time. Then press Accept result (Return).",
                "If the gate opened and no result arrives, a banner offers Keep waiting, Enter by hand and Re-run heat (\(rerun)). Enter by hand also works after the timer fails.",
            ]),
        HelpTopic(
            title: "Fixing a mistake",
            steps: [
                "Racer and car edits apply everywhere at once. A duplicate car number is refused.",
                "Before accepting, Re-run heat (\(rerun)) puts the heat back to Staged. Nothing is counted.",
                "On Race Control, a finished heat in the completed list has Edit times, Re-run, Void and Restore. Every change is kept in the Audit Log button in Event Settings.",
            ]),
        HelpTopic(
            title: "If the app quits mid-heat",
            steps: [
                "Reopen the event with \(MenuPaths.openRecent). Every accepted run is intact.",
                "A heat that was Armed or Running comes back Staged, because the timer is no longer armed. Check the track first.",
                "If a timer result had arrived but was not accepted, it comes back as the heat's saved result. Review it, then press Accept result, or press Re-run heat (\(rerun)) to discard it. Arm gate stays disabled until you do one of these.",
                "Times you typed but did not accept are gone: type them again. The exception is a typed result with a Jumped rail or Disabled lane, which is saved and comes back in the lane fields to review.",
                "With nothing saved, press Arm gate again or Enter by hand.",
            ]),
        HelpTopic(
            title: "If the laptop fails",
            steps: [
                "Beforehand, set Event Settings > Backups > Destination folder to a folder on an external drive (Choose folder…, \(chooseFolder)). A snapshot is written after each accepted heat; \(MenuPaths.backUpNow) (\(backUp)) writes one now, and the status line under the Race Control title shows the last one.",
                "On another Mac with Derby installed, plug in the drive and choose \(MenuPaths.restoreBackup) (\(restore)).",
                "Press Choose Backup Folder… and pick the folder that contains snapshots/ and assets/ (the whole destination folder, so the photos come across). Select the newest snapshot, choose a name and a location outside iCloud Drive, Desktop and Documents, then press Restore.",
                "Never use Open Event on a snapshot folder. A heat that was in play comes back Staged. The timer is not connected: connect it in Timer & Display and press Test connection.",
                "The restored event still points at the old Mac's backup folder. In Event Settings > Backups choose a folder on this Mac or the drive, press Back up now, and check the status line shows a new backup. Anything accepted after the newest snapshot is not in it: re-enter those heats.",
            ]),
    ]
}
