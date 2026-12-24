import Foundation

enum EventFolder {
    static let maxNameLength = 80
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
        stem = String(stem.prefix(maxNameLength)).trimmingCharacters(in: .whitespaces)
        return stem.isEmpty ? nil : "\(stem).\(fileExtension)"
    }

    private static func sanitised(_ title: String) -> String {
        let mapped = title.unicodeScalars.map { scalar -> Character in
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { return " " }
            if CharacterSet.controlCharacters.contains(scalar) || "/:\\".unicodeScalars.contains(scalar) {
                return "-"
            }
            return Character(scalar)
        }
        let collapsed = String(mapped).split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
        return String(collapsed.drop { $0 == "." || $0 == " " })
    }
}
