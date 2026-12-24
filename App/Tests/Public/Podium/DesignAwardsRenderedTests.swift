import AppKit
import DerbyCore
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class DesignAwardsRenderedTests: XCTestCase {
    private let canvas = CGSize(width: 1920, height: 1080)
    private let navy = ThemeToken.navy.hex
    private let navyDeep = ThemeToken.navyDeep.hex

    private func scene(count: Int, photos: Bool) -> DesignAwardsScene {
        let entries = (1...count).map { car(Int64($0), name: "Racer Number \($0)", number: $0 + 10) }
        let awards = entries.enumerated().map {
            DecidedAward(title: DesignAward.allCases[$0].title, winner: $1.id)
        }
        let group = DesignAwardGroup(
            level: .only(hawksLevel), bodyType: .only(.wood), label: "Hawks, Wood Block", awards: awards,
            undecidedCount: 0)
        return DesignAwardsScene(
            group: group, carsByEntry: Dictionary(uniqueKeysWithValues: entries.map { ($0.id, PodiumCar(entry: $0)) }),
            title: "Worthy Derby", troopLine: "Troop TX-2456", logo: nil, showPhotos: photos,
            photos: SyntheticPhotos(entries: photos ? entries.map(\.id) : []), onKey: { _ in })
    }

    private func hex(_ image: NSBitmapImageRep, _ x: Int, _ y: Int) -> UInt32 {
        guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return 0 }
        return UInt32(color.redComponent * 255 + 0.5) << 16 | UInt32(color.greenComponent * 255 + 0.5) << 8
            | UInt32(color.blueComponent * 255 + 0.5)
    }

    private let colorTolerance: UInt32 = 6
    private let edgeTolerance = 2

    private func isClose(_ actual: UInt32, to expected: UInt32) -> Bool {
        [16, 8, 0].allSatisfy { shift in
            let a = Int((actual >> UInt32(shift)) & 0xFF)
            let e = Int((expected >> UInt32(shift)) & 0xFF)
            return abs(a - e) <= Int(colorTolerance)
        }
    }

    private func assertBoundaries(
        _ actual: [Range<Int>], _ expected: [Range<Int>], _ message: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(actual.count, expected.count, "\(message): \(actual) vs \(expected)", file: file, line: line)
        for (a, e) in zip(actual, expected) {
            XCTAssertLessThanOrEqual(abs(a.lowerBound - e.lowerBound), edgeTolerance, message, file: file, line: line)
            XCTAssertLessThanOrEqual(abs(a.upperBound - e.upperBound), edgeTolerance, message, file: file, line: line)
        }
    }

    private func runs(_ image: NSBitmapImageRep, along range: Range<Int>, color: UInt32, at point: (Int) -> (Int, Int))
        -> [Range<Int>]
    {
        var found: [Range<Int>] = []
        var start: Int?
        for position in range {
            let (x, y) = point(position)
            let match = isClose(hex(image, x, y), to: color)
            if match, start == nil { start = position }
            if !match, let begin = start {
                found.append(begin..<position)
                start = nil
            }
        }
        if let begin = start { found.append(begin..<range.upperBound) }
        return found
    }

    private func check(count: Int, photos: Bool) async throws {
        let image = try await SnapshotRenderer.render(scene(count: count, photos: photos), size: canvas)
        let ids = (1...count).map { DecidedAward(title: "A", winner: EntryID(Int64($0))) }
        let cards = DesignAwardsLayout.cards(ids, photos: photos ? Set(ids.map(\.winner)) : [])
        let gridTop = SceneHeaderLayout.height + DesignAwardsLayout.verticalPadding
        let margin = DesignAwardsLayout.sideMargin
        let width = DesignAwardsLayout.cardWidth
        let gap = DesignAwardsLayout.gridSpacing

        let columns = runs(image, along: 0..<1920, color: navy) { ($0, gridTop + 16) }
        let wantColumns = (0..<min(count, DesignAwardsLayout.columns)).map {
            let left = margin + $0 * (width + gap)
            return left..<(left + width)
        }
        assertBoundaries(columns, wantColumns, "card columns")

        var top = gridTop
        let rowCount = (count + DesignAwardsLayout.columns - 1) / DesignAwardsLayout.columns
        let rowHeights = (0..<rowCount).map {
            cards[($0 * DesignAwardsLayout.columns)..<min(count, ($0 + 1) * DesignAwardsLayout.columns)]
                .map(\.height).max() ?? 0
        }
        var wantRows: [Range<Int>] = []
        for height in rowHeights {
            wantRows.append(top..<(top + height))
            top += height + gap
        }
        let rows = runs(image, along: gridTop..<1080, color: navy) { (margin + 16, $0) }
        assertBoundaries(rows, wantRows, "card rows")

        let bottom = wantRows.last?.upperBound ?? gridTop
        XCTAssertLessThanOrEqual(bottom, Int(canvas.height))
        for y in stride(from: bottom + 1, to: 1080, by: 7) {
            XCTAssertTrue(isClose(hex(image, margin + 100, y), to: navyDeep), "below the grid at y=\(y)")
        }
        for y in stride(from: gridTop, to: 1080, by: 7) {
            XCTAssertTrue(isClose(hex(image, 1920 - 20, y), to: navyDeep), "right margin at y=\(y)")
            XCTAssertTrue(isClose(hex(image, margin + width + gap / 2, y), to: navyDeep), "gutter at y=\(y)")
        }
    }

    func testFourCardsWithPhotosSitWhereTheLayoutPutsThemAndNothingSpillsOut() async throws {
        try await check(count: 4, photos: true)
    }

    func testFourCardsWithoutPhotosSitWhereTheLayoutPutsThem() async throws {
        try await check(count: 4, photos: false)
    }

    func testASingleCardSitsAtTheLeftOfTheGrid() async throws {
        try await check(count: 1, photos: true)
    }
}
