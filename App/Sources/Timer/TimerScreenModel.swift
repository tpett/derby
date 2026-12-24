import DerbyCore
import DerbyEngine
import DerbyStore
import DerbyTimer
import Foundation
import Observation

struct LaneMappingRow: Equatable, Identifiable {
    var lane: Int
    var sensor: Int
    var id: Int { lane }
}

struct TimerNoticeRow: Equatable, Identifiable {
    var id: Int
    var text: String
}

@MainActor
@Observable
final class TimerScreenModel {
    static let connectionTestSeconds = 5
    static let sensorChoiceFloor = 8

    private(set) var connectionTest = ConnectionTestState.idle
    private(set) var logLines: [String] = []
    private(set) var logStatus: String?
    private(set) var error: String?
    private(set) var detectedPorts: [String] = []
    private(set) var showSystemPorts = false

    @ObservationIgnored let hub: TimerHub
    @ObservationIgnored private let logWriter: any TimerLogWriting
    @ObservationIgnored private let logLimit: Int
    @ObservationIgnored private let ports: any SerialPortListing
    private var timerSettings: TimerSettings
    private(set) var isStartingTestRun = false
    private var hasStoredRows = false
    @ObservationIgnored private var clearedThrough: Int64 = 0
    @ObservationIgnored private var connectionTestGeneration = 0
    @ObservationIgnored private var testRunTask: Task<Void, Never>?
    @ObservationIgnored private var testRunGeneration = 0
    @ObservationIgnored private var window: TimerScheduledTask?

    init(
        hub: TimerHub, logWriter: any TimerLogWriting, ports: any SerialPortListing,
        logLimit: Int = 500
    ) {
        self.hub = hub
        self.logWriter = logWriter
        self.logLimit = logLimit
        self.ports = ports
        timerSettings = (try? hub.engine.timerSettings()) ?? TimerSettings()
        refreshPorts()
    }

    var engine: RaceEngine { hub.engine }
    var choice: TimerChoice { hub.choice }
    var laneCount: Int { engine.snapshot.settings.laneCount }
    var timerState: TimerState { engine.timerState }

    var selectedPort: String? { hub.serialPort }

    func refreshPorts() {
        detectedPorts = ports.portNames(includeSystem: showSystemPorts)
        if hub.serialPort == nil, detectedPorts.count == 1 { hub.selectSerialPort(detectedPorts[0]) }
    }

    func setShowSystemPorts(_ show: Bool) {
        showSystemPorts = show
        refreshPorts()
    }

    func selectPort(_ path: String) {
        hub.selectSerialPort(path)
    }

    func makeLab(store: TimerProfileStore) -> TimerLabModel {
        TimerLabModel(hub: hub, store: store, makeCaptureLink: { [hub] in hub.makeCaptureLink() })
    }

    var serialUnavailableReason: String? {
        if eventProfileName == nil { return TimerMessages.text(for: TimerSwitchError.noProfile) }
        if detectedPorts.isEmpty {
            return "No USB serial port found. Plug the timer in, then press Refresh ports."
        }
        guard let port = selectedPort else { return "Choose a serial port first." }
        if !detectedPorts.contains(port) {
            return "The chosen port is not plugged in. Plug the timer in, then press Refresh ports."
        }
        return nil
    }

    var connectionDetail: String? {
        guard choice == .usb else { return nil }
        switch timerState.connection {
        case .detached: return nil
        case .connected: return selectedPort.map { "Connected on \(($0 as NSString).lastPathComponent)." }
        case .disconnected:
            return "The timer is not answering. Check the USB cable and power; Derby retries every "
                + "\(RaceEngine.reconnectDelaySeconds) seconds."
        }
    }

    var connectionSummary: String {
        switch timerState.connection {
        case .detached: "No timer"
        case .connected(let model): model.map { "Timer connected: \($0)" } ?? "Timer connected"
        case .disconnected: "Timer disconnected. Retrying."
        }
    }

    var switchDisabledReason: String? {
        if connectionTest == .running { return "A connection test is running." }
        return hub.switchBlockedReason
    }

    var testConnectionDisabledReason: String? {
        if choice == .manual { return TimerMessages.text(for: TimerSwitchError.noTimerChosen) }
        if hub.isSwitching { return TimerMessages.text(for: TimerSwitchError.busy) }
        if let reason = hub.switchBlockedReason { return reason }
        if isStartingTestRun { return "The timer is arming." }
        if connectionTest == .running { return "A connection test is already running." }
        return nil
    }

    var testRunDisabledReason: String? {
        if choice == .manual { return TimerMessages.text(for: TimerSwitchError.noTimerChosen) }
        if let reason = hub.switchBlockedReason { return reason }
        if isStartingTestRun { return "The timer is arming." }
        if connectionTest == .running { return "A connection test is running." }
        return nil
    }

    var isTestRunActive: Bool { timerState.testRunActive }
    var canStopTestRun: Bool { isTestRunActive || isStartingTestRun }
    var canSimulateRun: Bool { hub.simulator != nil }

    var simulateRunDisabledReason: String? {
        isTestRunActive ? nil : "Start a test run first."
    }

    var eventProfileName: String? { (try? engine.timerSettings())?.profile?.name }

    var mapping: TimerLaneMapping { timerSettings.laneMapping(laneCount: laneCount) }

    var mappingRows: [LaneMappingRow] {
        mapping.sensors.enumerated().map { LaneMappingRow(lane: $0.offset + 1, sensor: $0.element) }
    }

    var sensorChoices: [Int] {
        Array(1...max(Self.sensorChoiceFloor, mapping.sensors.max() ?? 0))
    }

    var testRunRows: [TestRunRow] {
        TestRunRows.make(results: timerState.testRunResults, mapping: mapping, laneCount: laneCount)
    }

    var reverseLaneOrder: Bool { engine.snapshot.reverseLaneOrder }

    var laneOrderPreview: String {
        LaneRowOrder.preview(laneCount: laneCount, reversed: reverseLaneOrder)
    }

    var notices: [TimerNoticeRow] {
        timerState.notices.enumerated().map {
            TimerNoticeRow(id: $0.offset, text: TimerMessages.text(for: $0.element.warning))
        }
    }

    var saveLogDisabledReason: String? {
        logLines.isEmpty && !hasStoredRows ? "The timer log is empty." : nil
    }

    func select(_ next: TimerChoice) async {
        error = nil
        if let reason = switchDisabledReason {
            error = reason
            return
        }
        do { try await hub.select(next) } catch { self.error = TimerMessages.text(for: error) }
    }

    func testConnection() async {
        guard testConnectionDisabledReason == nil else { return }
        error = nil
        connectionTest = .running
        connectionTestGeneration += 1
        let mine = connectionTestGeneration
        let baseline = (try? engine.store.timerLog(newest: 1).last?.id) ?? 0
        do {
            try await hub.reattach()
        } catch {
            guard mine == connectionTestGeneration else { return }
            connectionTest = .finished(
                ConnectionTestReport(
                    link: .failed(TimerMessages.text(for: error)), bytesReceived: 0))
            return
        }
        guard mine == connectionTestGeneration else { return }
        window = hub.scheduler.schedule(afterSeconds: Self.connectionTestSeconds) { [weak self] in
            self?.finishConnectionTest(generation: mine, baseline: baseline)
        }
    }

    func cancelConnectionTest() {
        connectionTestGeneration += 1
        window?.cancel()
        window = nil
        connectionTest = .idle
    }

    private func finishConnectionTest(generation: Int, baseline: Int64) {
        guard generation == connectionTestGeneration else { return }
        window = nil
        let link: ConnectionTestReport.Link
        switch timerState.connection {
        case .detached: link = .notConnected
        case .connected(let model): link = .connected(model: model)
        case .disconnected(let reason): link = .disconnected(reason: reason)
        }
        do {
            let received = try engine.store.timerBytesReceived(after: baseline)
            connectionTest = .finished(ConnectionTestReport(link: link, bytesReceived: received))
        } catch {
            connectionTest = .finished(
                ConnectionTestReport(link: .failed("The timer log could not be read."), bytesReceived: 0))
        }
    }

    @discardableResult
    func beginTestRun() -> Task<Void, Never>? {
        guard testRunDisabledReason == nil else { return nil }
        error = nil
        testRunGeneration += 1
        let mine = testRunGeneration
        isStartingTestRun = true
        let task = Task { [weak self] in
            guard let self else { return }
            var failure: String?
            do { try await engine.startTestRun() } catch is CancellationError {} catch {
                failure = TimerMessages.text(for: error)
            }
            finishTestRunStart(generation: mine, failure: failure)
        }
        testRunTask = task
        return task
    }

    func startTestRun() async {
        await beginTestRun()?.value
    }

    private func finishTestRunStart(generation: Int, failure: String?) {
        guard generation == testRunGeneration else {
            if !isStartingTestRun { engine.stopTestRun() }
            return
        }
        isStartingTestRun = false
        testRunTask = nil
        error = failure
    }

    func stopTestRun() {
        testRunGeneration += 1
        testRunTask?.cancel()
        testRunTask = nil
        isStartingTestRun = false
        engine.stopTestRun()
    }

    func leave() {
        cancelConnectionTest()
        stopTestRun()
    }

    func simulateRun() async {
        error = nil
        if let reason = simulateRunDisabledReason {
            error = reason
            return
        }
        do { try await hub.simulateRun() } catch { self.error = TimerMessages.text(for: error) }
    }

    func assign(sensor: Int, toLane lane: Int) {
        edit { try engine.assignTimerSensor(sensor, toLane: lane) }
    }

    func setReverseLaneOrder(_ reversed: Bool) {
        edit { try engine.updateTimerSettings { $0.reverseLaneOrder = reversed } }
    }

    func clearNotices() {
        engine.clearTimerNotices()
    }

    private func edit(_ change: () throws -> Void) {
        error = nil
        do { try change() } catch { self.error = TimerMessages.text(for: error) }
        timerSettings = (try? engine.timerSettings()) ?? timerSettings
    }

    func refreshLog() {
        do {
            let rows = try engine.store.timerLog(newest: logLimit)
            if hasStoredRows != !rows.isEmpty { hasStoredRows = !rows.isEmpty }
            let shown = rows.filter { ($0.id ?? 0) > clearedThrough }.map(Self.line)
            if shown != logLines { logLines = shown }
        } catch {
            self.error = "The timer log could not be read."
        }
    }

    func clearLog() {
        clearedThrough = (try? engine.store.timerLog(newest: 1).last?.id) ?? clearedThrough
        logLines = []
    }

    func saveLog(to url: URL) async {
        do {
            let rows = try engine.store.timerLog(newest: nil)
            guard !rows.isEmpty else { return }
            let text = rows.map(Self.line).joined(separator: "\n") + "\n"
            let writer = logWriter
            try await Task.detached { try writer.write(text, to: url) }.value
            logStatus = "Saved \(rows.count) \(rows.count == 1 ? "line" : "lines") to \(url.lastPathComponent)."
            error = nil
        } catch {
            logStatus = nil
            self.error = "The log could not be saved: \(error.localizedDescription)"
        }
    }

    private static func line(_ record: TimerLogRecord) -> String {
        TimerLog.line(record.direction == .rx ? .inbound : .outbound, record.bytes, at: record.at.date)
    }
}
