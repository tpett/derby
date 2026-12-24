import DerbyCore
import GRDB

extension Row {
    func rawEnum<E: RawRepresentable>(_ column: String, as _: E.Type = E.self) throws -> E
    where E.RawValue == String {
        let text: String = self[column]
        guard let value = E(rawValue: text) else {
            throw EventStoreError.invalidValue(column: column, value: text)
        }
        return value
    }
}

/// A grouping dimension of an award: one concrete value, or the explicit `all` of a merged dimension.
public enum AwardDimension<Value: Hashable & Sendable>: Hashable, Sendable {
    case all
    case value(Value)
}

public protocol AwardDimensionValue {
    var storageText: String { get }
    init?(storageText: String)
}

extension LevelID: AwardDimensionValue {
    public var storageText: String { String(rawValue) }
    public init?(storageText: String) {
        guard let raw = Int64(storageText) else { return nil }
        self.init(raw)
    }
}

extension BodyType: AwardDimensionValue {
    public var storageText: String { rawValue }
    public init?(storageText: String) { self.init(rawValue: storageText) }
}

let awardDimensionAll = "all"

extension AwardDimension where Value: AwardDimensionValue {
    var storageText: String {
        switch self {
        case .all: awardDimensionAll
        case .value(let value): value.storageText
        }
    }

    static func decode(_ row: Row, _ column: String) throws -> Self {
        let text: String = row[column]
        if text == awardDimensionAll { return .all }
        guard let value = Value(storageText: text) else {
            throw EventStoreError.invalidValue(column: column, value: text)
        }
        return .value(value)
    }
}
