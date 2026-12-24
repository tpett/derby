import AppKit
import CoreGraphics
import ProjectorCore

func displayUUID(of screen: NSScreen) -> DisplayID? {
    guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
        let cfUUID = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
        let string = CFUUIDCreateString(nil, cfUUID) as String?
    else { return nil }
    return DisplayID(uuid: string)
}

func cgDisplayID(of screen: NSScreen) -> CGDirectDisplayID? {
    (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
}

func currentScreens() -> [(screen: NSScreen, info: ScreenInfo)] {
    let all = NSScreen.screens
    return all.compactMap { screen in
        guard let id = displayUUID(of: screen) else { return nil }
        let info = ScreenInfo(id: id, name: screen.localizedName, frame: screen.frame, isMain: screen == all.first)
        return (screen, info)
    }
}

func describe(_ info: ScreenInfo) -> String {
    let f = info.frame
    return "\(info.name) \(Int(f.width))x\(Int(f.height)) at (\(Int(f.minX)),\(Int(f.minY))) uuid=\(info.id.uuid)"
        + (info.isMain ? " main" : "")
}

func mirroringSummary() -> String {
    var count: UInt32 = 0
    CGGetActiveDisplayList(0, nil, &count)
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    CGGetActiveDisplayList(count, &ids, &count)
    let mirrored = ids.prefix(Int(count)).filter { CGDisplayIsInMirrorSet($0) != 0 }
    let pairs = mirrored.map { "\($0)->\(CGDisplayMirrorsDisplay($0))" }
    return "mirroring=\(!mirrored.isEmpty) active=\(count) mirrorSet=\(pairs)"
}

func environmentSummary() -> String {
    let os = ProcessInfo.processInfo.operatingSystemVersionString
    return "os=\(os) separateSpaces=\(NSScreen.screensHaveSeparateSpaces) \(mirroringSummary())"
}
