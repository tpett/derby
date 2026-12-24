import Foundation

public struct ProfileTestFailure: Hashable, Sendable {
    public let lineNumber: Int
    public let text: String
    public let column: Int
    public let message: String

    public init(lineNumber: Int, text: String, column: Int, message: String) {
        self.lineNumber = lineNumber
        self.text = text
        self.column = column
        self.message = message
    }

    /// The message, the line, and a caret under the column.
    public var explanation: String {
        let caret = String(repeating: " ", count: max(column - 1, 0)) + "^"
        return "Line \(lineNumber), column \(column): \(message)\n\(text)\n\(caret)"
    }
}

public struct ProfileTestReport: Sendable {
    public struct Line: Hashable, Sendable {
        public let number: Int
        public let text: String
        public let outcome: FrameOutcome
    }

    public init() {}

    public var validationIssues: [ProfileIssue] = []
    /// The first `ProfileTester.maximumLines`; `lineCount` is the total.
    public var lines: [Line] = []
    public var lineCount = 0
    /// The first `ProfileTester.maximumHeats`; `heatCount` is the total.
    public var heats: [[LaneResult]] = []
    public var heatCount = 0
    public var firstFailure: ProfileTestFailure?
    public var unmatchedLineCount = 0
    public var unterminatedByteCount = 0
    public var missingIdentification = false
    /// Input beyond `ProfileTester.maximumBytes`, which was not tested.
    public var truncatedBytes = 0
}

public enum ProfileTester {
    public static let maximumBytes = 1 << 20
    public static let maximumLines = 1000
    public static let maximumHeats = 200

    public static func test(profile: TimerProfile, bytes: Data) -> ProfileTestReport {
        test(profile: profile, segments: [bytes])
    }

    /// Each segment is one connection; a frame cut off at the end of one never joins the next.
    /// Runs the same framer, rules and interpreter the live parser uses.
    public static func test(profile: TimerProfile, segments: [Data]) -> ProfileTestReport {
        var report = ProfileTestReport()
        let compiled: CompiledTimerProfile
        var framer: ProfileFramer
        do {
            compiled = try profile.compiled()
            framer = try ProfileFramer(framing: profile.framing)
        } catch let error as ProfileValidationError {
            report.validationIssues = error.issues
            return report
        } catch {
            report.validationIssues = [ProfileIssue(field: "framing", message: "The framing could not be read.")]
            return report
        }
        var interpreter = FrameInterpreter(usesPartialResults: compiled.usesPartialResults)
        var sawModel = false
        var budget = maximumBytes
        for segment in segments {
            if Task.isCancelled { break }
            let input = segment.prefix(budget)
            budget -= input.count
            report.truncatedBytes += segment.count - input.count
            framer.clear()
            interpreter.clear()
            for item in framer.appendItems(Data(input)) {
                guard case .frame(let frame) = item else {
                    let dropped = interpreter.apply(item, compiled: compiled)
                    if report.firstFailure == nil, let message = dropped.diagnostics.first?.message {
                        report.firstFailure = ProfileTestFailure(
                            lineNumber: report.lineCount + 1, text: "", column: 1, message: message)
                    }
                    continue
                }
                report.lineCount += 1
                let outcome = compiled.evaluate(frame: frame)
                let text = ByteEscapes.encode(frame)
                if report.lines.count < maximumLines {
                    report.lines.append(.init(number: report.lineCount, text: text, outcome: outcome))
                }
                switch outcome {
                case .unmatched: report.unmatchedLineCount += 1
                case .failed(let failure) where report.firstFailure == nil:
                    report.firstFailure = ProfileTestFailure(
                        lineNumber: report.lineCount, text: text,
                        column: ByteEscapes.encode(frame.prefix(failure.column - 1)).count + 1,
                        message: failure.message)
                default: break
                }
                switch interpreter.apply(outcome, frame: frame).event {
                case .result(let lanes):
                    report.heatCount += 1
                    if report.heats.count < maximumHeats { report.heats.append(lanes.map { $0.applyingNoTimeRule() }) }
                case .model: sawModel = true
                default: break
                }
            }
        }
        report.unterminatedByteCount = framer.pendingCount
        report.missingIdentification = profile.expectsIdentification && !sawModel
        return report
    }
}
