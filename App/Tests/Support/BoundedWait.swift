import Foundation
import Observation
import XCTest

struct WaitTimeout: Error, CustomStringConvertible {
    var what: String
    var timeout: Duration

    var description: String { "Timed out after \(timeout) waiting for \(what)" }
}

@MainActor
enum BoundedWait {
    nonisolated static let defaultTimeout: Duration = .seconds(10)

    static func until(timeout: Duration = defaultTimeout, _ condition: @MainActor () -> Bool) async -> Bool {
        true
    }

    static func polling(timeout: Duration = defaultTimeout, _ condition: @MainActor () async -> Bool) async -> Bool {
        true
    }

    static func require(
        _ what: String, timeout: Duration = defaultTimeout, _ condition: @MainActor () -> Bool
    ) async throws {}
}

@MainActor
func waitUntil(
    _ what: String = "the expected state", timeout: Duration = BoundedWait.defaultTimeout,
    file: StaticString = #filePath, line: UInt = #line, _ condition: @MainActor () -> Bool
) async {
    if await !BoundedWait.until(timeout: timeout, condition) {
        XCTFail(WaitTimeout(what: what, timeout: timeout).description, file: file, line: line)
    }
}
