import DerbyEngine
import Foundation

struct BrandingPreview: Equatable {
    let title: String
    let troopLine: String?
    let logoURL: URL?

    init(title: String, troopLine: String?, logoURL: URL?) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = (trimmed.isEmpty ? RaceEngine.defaultTitle : trimmed).uppercased()
        let line = troopLine?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.troopLine = line.isEmpty ? nil : "\(line) · Race Day".uppercased()
        self.logoURL = logoURL
    }
}
