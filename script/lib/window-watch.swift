// Polls the window server until the watched process exits and reports every window of the named app
// that is ordered in and overlaps a display. Usage: window-watch <executable-path-fragment> <pid-to-wait-for>
// Windows are matched by their owner process's executable path, since the window owner name is the bundle name.
import AppKit
import CoreGraphics
import Darwin
import Foundation

let owner = CommandLine.arguments[1]

func executablePath(_ pid: pid_t) -> String {
    var buffer = [CChar](repeating: 0, count: 4096)
    return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : ""
}
let waitPid = pid_t(CommandLine.arguments[2]) ?? 0

func displays() -> [CGRect] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 16)
    var count: UInt32 = 0
    CGGetActiveDisplayList(16, &ids, &count)
    return ids.prefix(Int(count)).map { CGDisplayBounds($0) }
}

var seen: [Int: String] = [:]
var ordered: [Int: String] = [:]
var polls = 0
let initialFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
var fronts = Set<String>()
repeat {
    polls += 1
    fronts.insert(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none")
    let screens = displays()
    let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    for window in info where executablePath(pid_t(window[kCGWindowOwnerPID as String] as? Int ?? 0)).contains(owner) {
        let alpha = window[kCGWindowAlpha as String] as? Double ?? 1
        let boundsDict = window[kCGWindowBounds as String] as? NSDictionary
        let number = window[kCGWindowNumber as String] as? Int ?? 0
        if let b = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0 as CFDictionary) }) {
            ordered[number] = "\(window[kCGWindowName as String] as? String ?? "untitled") \(Int(b.minX)),\(Int(b.minY)) \(Int(b.width))x\(Int(b.height)) alpha \(alpha)"
        }
        guard alpha > 0, let boundsDict, let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
            screens.contains(where: { $0.intersects(bounds) })
        else { continue }
        seen[number] = "\(window[kCGWindowName as String] as? String ?? "untitled") \(bounds) alpha \(alpha)"
    }
    usleep(20_000)
} while waitPid == 0 ? polls < 1 : kill(waitPid, 0) == 0

let stolen = fronts.subtracting([initialFront])
print("window-watch: frontmost \(initialFront), also seen frontmost: \(stolen.sorted())")
print("window-watch: \(ordered.count) ordered in anywhere, \(seen.count) visible window(s) of \(owner) in \(polls) polls")
for (number, description) in seen.sorted(by: { $0.key < $1.key }) { print("  VISIBLE #\(number) \(description)") }
for (number, description) in ordered.sorted(by: { $0.key < $1.key }) { print("  ordered #\(number) \(description)") }
exit(seen.isEmpty && stolen.isEmpty ? 0 : 1)
