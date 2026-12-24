struct HelpTopic: Equatable {
    let title: String
    let steps: [String]
}

enum HelpContent {
    static let topics: [HelpTopic] = [
        HelpTopic(
            title: "Race day, step by step",
            steps: [
                "Create or open the event from the File menu, then set the title, levels and grouping in Event Settings.",
                "Roster & Check-in: add racers, weigh and inspect each car and take its photo. File > Print prints the check-in sheet.",
                "Heat Schedule: build the schedule. Grouping and lane count lock after the first accepted heat.",
                "Race Control: stage a heat, arm it, race, review the times, then accept. Projector > Open Public Screen shows the audience display.",
                "Run off any tie that affects an award, build the champion race, then show the podiums from the Projector menu.",
            ]),
        HelpTopic(
            title: "Fixing a mistake",
            steps: [
                "Racer and car edits apply everywhere at once. A duplicate car number is refused.",
                "Before accepting, the Re-run heat button on Race Control puts the heat back to Staged. Nothing is counted.",
                "An accepted time, outcome or lane can be edited in place on any heat. Every change is kept in the Audit Log in Event Settings.",
                "A voided heat stops counting and can be restored at any time.",
            ]),
        HelpTopic(
            title: "If the app quits mid-heat",
            steps: [
                "Reopen the event with File > Open Recent. Every accepted run is intact.",
                "A heat that was Armed or Running comes back Staged, because the timer is no longer armed. Check the track, then arm it again.",
                "A timer result that had arrived but was not accepted comes back as the pending result. Times typed but not accepted are gone: type them again.",
            ]),
        HelpTopic(
            title: "If the laptop fails",
            steps: [
                "Keep a backup folder on an external drive: Event Settings > Backups. A snapshot is written after each accepted heat.",
                "On another Mac with Derby installed, plug in the drive and choose File > Restore From Backup…",
                "Choose Backup Folder… and pick the folder that contains snapshots, select the newest one and restore. Never use Open Event on a snapshot folder.",
                "Copy the whole backup folder, never a live event folder, so the photos come across.",
            ]),
    ]
}
