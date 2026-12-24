import SwiftUI

struct ShortcutChord: Hashable {
    let key: Character
    private let modifierBits: Int

    var modifiers: EventModifiers { EventModifiers(rawValue: modifierBits) }

    init(key: Character, modifiers: EventModifiers) {
        self.key = key
        modifierBits = modifiers.rawValue
    }

    var hint: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + key.uppercased()
    }
}

enum ShortcutScope: Hashable {
    case global
    case screen(SidebarScreen)

    /// A screen's sheets and forms belong to that screen: only it can be on screen with them.
    func canShowWith(_ other: ShortcutScope) -> Bool {
        switch (self, other) {
        case (.screen(let first), .screen(let second)): first == second
        default: true
        }
    }
}

struct ShortcutBinding: Hashable {
    let name: String
    let chord: ShortcutChord
    let scope: ShortcutScope
}

/// Every keyboard shortcut a view or menu binds goes through here, so duplicates are testable.
enum AppShortcut: CaseIterable {
    case newEvent, openEvent, restoreBackup, backUpNow, print, settings, help, timerLab, openPublicScreen
    case championBuild, scheduleBuild
    case rosterSave, rosterOverride, rosterNew
    case logoChoose, backupFolderChoose, auditReload
    case testConnection, testRun, simulateRun, clearLog, saveLog, timerLabSave

    var name: String { String(describing: self) }

    var key: Character {
        switch self {
        case .newEvent, .rosterNew: "n"
        case .openEvent, .rosterOverride: "o"
        case .restoreBackup, .testRun, .auditReload: "r"
        case .backUpNow: "u"
        case .print, .openPublicScreen: "p"
        case .settings: ","
        case .help: "?"
        case .timerLab, .logoChoose: "l"
        case .championBuild: "c"
        case .scheduleBuild, .backupFolderChoose: "b"
        case .rosterSave, .saveLog, .timerLabSave: "s"
        case .testConnection: "t"
        case .simulateRun: "g"
        case .clearLog: "k"
        }
    }

    var modifiers: EventModifiers {
        switch self {
        case .newEvent, .restoreBackup, .openPublicScreen, .logoChoose, .backupFolderChoose: [.command, .option]
        case .backUpNow, .timerLab, .championBuild, .scheduleBuild, .rosterOverride, .rosterNew, .testRun,
            .simulateRun, .saveLog:
            [.command, .shift]
        case .openEvent, .print, .settings, .help, .rosterSave, .auditReload, .testConnection, .clearLog,
            .timerLabSave:
            .command
        }
    }

    var scope: ShortcutScope {
        switch self {
        case .newEvent, .openEvent, .restoreBackup, .backUpNow, .print, .settings, .help, .timerLab,
            .openPublicScreen:
            .global
        case .championBuild, .scheduleBuild: .screen(.schedule)
        case .rosterSave, .rosterOverride, .rosterNew: .screen(.roster)
        case .logoChoose, .backupFolderChoose, .auditReload: .screen(.settings)
        case .testConnection, .testRun, .simulateRun, .clearLog, .saveLog, .timerLabSave: .screen(.timerDisplay)
        }
    }

    var chord: ShortcutChord { ShortcutChord(key: key, modifiers: modifiers) }

    var menuTitle: String? {
        switch self {
        case .newEvent: "New Event…"
        case .openEvent: "Open Event…"
        case .restoreBackup: "Restore From Backup…"
        case .backUpNow: "Back Up Now"
        case .settings: "Settings…"
        case .help: "Derby Help"
        case .timerLab: "Timer Lab…"
        case .openPublicScreen: "Open Public Screen"
        default: nil
        }
    }

    var menuName: String {
        switch self {
        case .settings: "Derby"
        case .help: "Help"
        case .timerLab: "Go"
        case .openPublicScreen: "Projector"
        default: "File"
        }
    }
}

enum MenuPaths {
    static let openRecentTitle = "Open Recent"
    static let openRecent = "File > \(openRecentTitle)"
    static let restoreBackup = path(.restoreBackup)
    static let backUpNow = path(.backUpNow)
    static let timerLab = path(.timerLab)
    static let openPublicScreen = path(.openPublicScreen)
    static let printCheckIn = "File > \(PrintCommand.menuTitle(for: .checkInSheet))"

    static var all: [String] {
        AppShortcut.allCases.compactMap { $0.menuTitle == nil ? nil : path($0) } + [openRecent, printCheckIn]
    }

    private static func path(_ shortcut: AppShortcut) -> String {
        "\(shortcut.menuName) > \(shortcut.menuTitle ?? "")"
    }
}

enum ShortcutRegistry {
    static var all: [ShortcutBinding] {
        var bindings = AppShortcut.allCases.map {
            ShortcutBinding(name: $0.name, chord: $0.chord, scope: $0.scope)
        }
        bindings += SidebarScreen.allCases.map {
            ShortcutBinding(
                name: "go.\($0)", chord: ShortcutChord(key: $0.shortcutDigit, modifiers: [.option, .command]),
                scope: .global)
        }
        bindings += ProjectorSceneKind.allCases.map {
            ShortcutBinding(
                name: "scene.\($0)",
                chord: ShortcutChord(key: $0.shortcutKey.character, modifiers: ProjectorSceneKind.shortcutModifiers),
                scope: .global)
        }
        bindings += RaceControlCommand.allCases.map {
            ShortcutBinding(
                name: "\($0)", chord: ShortcutChord(key: $0.key.character, modifiers: $0.modifiers),
                scope: .screen(.raceControl))
        }
        return bindings
    }
}

extension View {
    func keyboardShortcut(_ shortcut: AppShortcut) -> some View {
        keyboardShortcut(KeyEquivalent(shortcut.key), modifiers: shortcut.modifiers)
    }
}
