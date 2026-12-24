import Foundation

enum EventFolder {
    static let maxNameLength = 80
    static let maxFileNameBytes = 255
    static let fileExtension = "derby"
    static let applicationFolderName = "Derby"

    static func defaultParent(applicationSupport: URL) -> URL {
        applicationSupport.appending(path: applicationFolderName, directoryHint: .isDirectory)
    }

    static func url(in parent: URL, title: String) -> URL? {
        folderName(for: title).map { parent.appending(path: $0) }
    }

    static func folderName(for title: String) -> String? {
        var stem = sanitised(title)
        if stem.lowercased().hasSuffix(".\(fileExtension)") {
            stem = String(stem.dropLast(fileExtension.count + 1))
        }
        let suffix = ".\(fileExtension)"
        guard
            let bounded = prefix(of: stem, maxCharacters: maxNameLength, maxBytes: maxFileNameBytes - suffix.utf8.count)
        else { return nil }
        stem = bounded.trimmingCharacters(in: .whitespaces)
        return stem.isEmpty ? nil : stem + suffix
    }

    /// Nil when one grapheme alone exceeds the byte budget; dropping it silently would change the name.
    private static func prefix(of text: String, maxCharacters: Int, maxBytes: Int) -> String? {
        var result = ""
        var bytes = 0
        for character in text.prefix(maxCharacters) {
            let size = String(character).utf8.count
            if size > maxBytes { return nil }
            if bytes + size > maxBytes { break }
            result.append(character)
            bytes += size
        }
        return result
    }

    private static func sanitised(_ title: String) -> String {
        let mapped = title.unicodeScalars.map { scalar -> Character in
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { return " " }
            if scalar.properties.generalCategory == .control || "/:\\".unicodeScalars.contains(scalar) {
                return "-"
            }
            return Character(scalar)
        }
        let collapsed = String(mapped).split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
        return String(collapsed.drop { $0 == "." || $0 == " " })
    }
}
