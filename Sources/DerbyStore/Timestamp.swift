import Foundation
import GRDB

/// A wall-clock instant as integer microseconds since 1970, stored without loss.
public struct Timestamp: Hashable, Comparable, Sendable, DatabaseValueConvertible {
    public var microsecondsSinceEpoch: Int64

    public init(microsecondsSinceEpoch: Int64) {
        self.microsecondsSinceEpoch = microsecondsSinceEpoch
    }

    /// Nil when the date is not finite or its microseconds do not fit in an `Int64`.
    public init?(_ date: Date) {
        let micros = (date.timeIntervalSince1970 * 1_000_000).rounded()
        guard let exact = Int64(exactly: micros) else { return nil }
        microsecondsSinceEpoch = exact
    }

    public var date: Date {
        Date(timeIntervalSince1970: Double(microsecondsSinceEpoch) / 1_000_000)
    }

    public static func < (a: Self, b: Self) -> Bool {
        a.microsecondsSinceEpoch < b.microsecondsSinceEpoch
    }

    public var databaseValue: DatabaseValue { microsecondsSinceEpoch.databaseValue }

    public static func fromDatabaseValue(_ dbValue: DatabaseValue) -> Self? {
        Int64.fromDatabaseValue(dbValue).map(Self.init(microsecondsSinceEpoch:))
    }
}
