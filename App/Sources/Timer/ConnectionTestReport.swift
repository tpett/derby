struct ConnectionTestReport: Equatable {
    enum Link: Equatable {
        case connected(model: String?)
        case disconnected(reason: String?)
        case notConnected
        case failed(String)
    }

    var link: Link
    /// Bytes the timer sent after the test started.
    var bytesReceived: Int

    var summary: String {
        switch link {
        case .connected(let model):
            let name = model.map { "Connected to \($0)." } ?? "Connected."
            guard bytesReceived > 0 else { return "\(name) Nothing arrived in 5 seconds." }
            let unit = bytesReceived == 1 ? "byte" : "bytes"
            return "\(name) \(bytesReceived) \(unit) arrived in 5 seconds."
        case .disconnected(let reason):
            return reason.map { "The timer disconnected: \($0)." } ?? "The timer disconnected."
        case .notConnected: return "No timer is connected."
        case .failed(let message): return message
        }
    }
}

enum ConnectionTestState: Equatable {
    case idle
    case running
    case finished(ConnectionTestReport)
}
