import GRDB

/// Why SQLite refused an operation, in terms a caller can act on.
public enum EventStoreFailure: Equatable, Sendable {
    case diskFull, readOnly, cannotOpen, corrupt, busy

    public init?(classifying error: Error) {
        guard let database = error as? DatabaseError else { return nil }
        switch database.resultCode.primaryResultCode {
        case .SQLITE_FULL: self = .diskFull
        case .SQLITE_READONLY: self = .readOnly
        case .SQLITE_CANTOPEN: self = .cannotOpen
        case .SQLITE_CORRUPT, .SQLITE_NOTADB: self = .corrupt
        case .SQLITE_BUSY, .SQLITE_LOCKED: self = .busy
        default: return nil
        }
    }
}
