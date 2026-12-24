import Foundation

public struct ProfileProblem: Hashable, Sendable {
    public let fileName: String
    public let message: String
}

public struct ProfileListing: Sendable {
    public var profiles: [TimerProfile]
    public var problems: [ProfileProblem]
}

/// Custom profiles as one `<id>.json` file each, so they can be copied between laptops and events.
public struct TimerProfileStore: Sendable {
    public static let maximumFileBytes = 262_144

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public func list() throws -> ProfileListing {
        guard FileManager.default.fileExists(atPath: directory.path) else {
            return ProfileListing(profiles: [], problems: [])
        }
        var listing = ProfileListing(profiles: [], problems: [])
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files {
            do {
                listing.profiles.append(try read(file))
            } catch {
                listing.problems.append(ProfileProblem(fileName: file.lastPathComponent, message: Self.message(error)))
            }
        }
        listing.profiles.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return listing
    }

    public func save(_ profile: TimerProfile) throws {
        if BuiltInTimerProfiles.profile(id: profile.id) != nil { throw ProfileFileError.reservedId(profile.id) }
        let issues = profile.validate()
        guard issues.isEmpty else { throw ProfileValidationError(issues: issues) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try profile.encoded().write(to: file(for: profile.id), options: .atomic)
    }

    public func delete(id: String) throws {
        let url = file(for: id)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    @discardableResult
    public func duplicate(_ profile: TimerProfile) throws -> TimerProfile {
        let taken = try takenIDs()
        var copy = profile
        var attempt = 1
        repeat {
            let suffix = attempt == 1 ? "-copy" : "-copy-\(attempt)"
            copy.id = profile.id + suffix
            copy.name = profile.name + (attempt == 1 ? " copy" : " copy \(attempt)")
            attempt += 1
        } while taken.contains(copy.id)
        try save(copy)
        return copy
    }

    public func export(_ profile: TimerProfile, to url: URL) throws {
        try profile.encoded().write(to: url, options: .atomic)
    }

    @discardableResult
    public func importProfile(from url: URL) throws -> TimerProfile {
        var profile = try TimerProfile.decode(Self.boundedData(url))
        let issues = profile.validate()
        guard issues.isEmpty else { throw ProfileValidationError(issues: issues) }
        let taken = try takenIDs()
        let original = profile
        var attempt = 1
        while taken.contains(profile.id) {
            attempt += 1
            profile.id = "\(original.id)-\(attempt)"
            profile.name = "\(original.name) \(attempt)"
        }
        try save(profile)
        return profile
    }

    private func takenIDs() throws -> Set<String> {
        Set(BuiltInTimerProfiles.all.map(\.id) + (try list().profiles.map(\.id)))
    }

    private func file(for id: String) -> URL {
        directory.appendingPathComponent(id + ".json")
    }

    private func read(_ url: URL) throws -> TimerProfile {
        let profile = try TimerProfile.decode(Self.boundedData(url))
        let issues = profile.validate()
        guard issues.isEmpty else { throw ProfileValidationError(issues: issues) }
        return profile
    }

    public static func boundedData(_ url: URL, limit: Int = maximumFileBytes) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw ProfileFileError.tooLarge(bytes: data.count) }
        return data
    }

    public static func message(_ error: any Error) -> String {
        switch error {
        case let error as ProfileFileError: error.message
        case let error as ProfileValidationError: error.message
        default: error.localizedDescription
        }
    }
}
