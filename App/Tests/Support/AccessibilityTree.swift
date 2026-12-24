import AppKit

/// What assistive technology reads from a hosted view: the elements, their text and the frames a click lands in.
@MainActor
enum AccessibilityTree {
    struct Element: CustomStringConvertible {
        var role: String
        var label: String
        var value: String
        var frame: CGRect

        var text: String { [label, value].filter { !$0.isEmpty }.joined(separator: ", ") }
        var primaryText: String { label.isEmpty ? value : label }
        var description: String { "\(role) \"\(text)\" \(Int(frame.width))x\(Int(frame.height))" }
    }

    static func elements(in root: NSObject) -> [Element] {
        var found: [Element] = []
        func visit(_ object: NSObject) {
            let frame = (read(object, "accessibilityFrame") as? NSValue)?.rectValue ?? .zero
            found.append(
                Element(
                    role: read(object, "accessibilityRole") as? String ?? "",
                    label: read(object, "accessibilityLabel") as? String ?? "",
                    value: stringValue(read(object, "accessibilityValue")),
                    frame: frame))
            for child in read(object, "accessibilityChildren") as? [NSObject] ?? [] { visit(child) }
        }
        visit(root)
        return found
    }

    static func read(_ object: NSObject, _ key: String) -> Any? {
        object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
    }

    private static func stringValue(_ value: Any?) -> String {
        switch value {
        case let text as String: text
        case let number as NSNumber: number.stringValue
        default: ""
        }
    }

    /// Presses the first button with this label, the way assistive technology would; false if there is none.
    @discardableResult
    static func press(_ label: String, in root: NSObject) -> Bool {
        func visit(_ object: NSObject) -> Bool {
            if read(object, "accessibilityRole") as? String == NSAccessibility.Role.button.rawValue,
                read(object, "accessibilityLabel") as? String == label
            {
                let press = NSSelectorFromString("accessibilityPerformPress")
                guard object.responds(to: press) else { return false }
                _ = object.perform(press)
                return true
            }
            return (read(object, "accessibilityChildren") as? [NSObject] ?? []).contains(where: visit)
        }
        return visit(root)
    }
}
