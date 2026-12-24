import AppKit
import ProjectorCore

if CommandLine.arguments.contains("--list") {
    let store = RememberedScreenStore(storage: DefaultsStorage())
    _ = NSApplication.shared
    print(environmentSummary())
    for (index, entry) in currentScreens().enumerated() { print("screen[\(index)] \(describe(entry.info))") }
    print("remembered=\(store.remembered?.uuid ?? "-")")
    print("resolution=\(resolveScreen(remembered: store.remembered, in: currentScreens().map(\.info)))")
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let controller = Controller()
let delegate = ControlWindowDelegate(controller: controller)
app.delegate = delegate
app.run()
