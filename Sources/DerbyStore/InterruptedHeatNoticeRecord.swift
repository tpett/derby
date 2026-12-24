import GRDB

/// The single row that keeps the interrupted-heat notice until the operator acknowledges it.
public struct InterruptedHeatNoticeRecord: Hashable, Sendable, Codable, FetchableRecord,
    MutablePersistableRecord
{
    public static let databaseTableName = "interrupted_heat_notice"

    public var id: Int64? = 1
    public var heatID: Int64
    public var hadPendingResult: Bool

    public init(heatID: Int64, hadPendingResult: Bool) {
        self.heatID = heatID
        self.hadPendingResult = hadPendingResult
    }

    enum CodingKeys: String, CodingKey {
        case id
        case heatID = "heat_id"
        case hadPendingResult = "had_pending_result"
    }
}

extension EventStore {
    public func interruptedHeatNotice() throws -> InterruptedHeatNoticeRecord? {
        try database.read { try InterruptedHeatNoticeRecord.fetchOne($0) }
    }
}

extension AuditTransaction {
    public func replaceInterruptedHeatNotice(with notice: InterruptedHeatNoticeRecord?) throws {
        try clearInterruptedHeatNotice()
        guard var notice else { return }
        _ = try insert(&notice)
    }

    public func clearInterruptedHeatNotice() throws {
        if let stored = try fetchOne(InterruptedHeatNoticeRecord.all()) { try delete(stored, reason: nil) }
    }
}
