public protocol ScreenStorage: AnyObject {
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
}

public struct RememberedScreenStore {
    public static let defaultKey = "projectorDisplayUUID"

    private let storage: ScreenStorage
    private let key: String

    public init(storage: ScreenStorage, key: String = defaultKey) {
        self.storage = storage
        self.key = key
    }

    public var remembered: DisplayID? {
        guard let raw = storage.string(forKey: key) else { return nil }
        let id = DisplayID(uuid: raw)
        return id.uuid.isEmpty ? nil : id
    }

    public func remember(_ id: DisplayID) {
        storage.set(id.uuid, forKey: key)
    }

    public func forget() {
        storage.set(nil, forKey: key)
    }
}
