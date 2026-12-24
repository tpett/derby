import DerbyCore
import XCTest

@testable import DerbyApp

final class PodiumLayoutTests: XCTestCase {
    private func steps(_ places: [Int]) -> [PodiumStep] {
        places.map { PodiumStep(place: $0, cars: []) }
    }

    func testWinnerStandsInTheMiddleOfThree() {
        XCTAssertEqual(PodiumLayout.displayOrder(steps([1, 2, 3])).map(\.place), [2, 1, 3])
    }

    func testTwoStepsPutTheRunnerUpBesideTheWinner() {
        XCTAssertEqual(PodiumLayout.displayOrder(steps([1, 2])).map(\.place), [2, 1])
    }

    func testOneStepAndNoSteps() {
        XCTAssertEqual(PodiumLayout.displayOrder(steps([1])).map(\.place), [1])
        XCTAssertEqual(PodiumLayout.displayOrder([]), [])
    }

    func testLowerPlacesGetShorterPedestals() {
        let heights = (1...4).map(PodiumLayout.pedestalHeight)
        XCTAssertEqual(heights, heights.sorted(by: >))
        XCTAssertEqual(Set(heights.prefix(3)).count, 3)
    }

    func testWinnerNameIsLargerThanOtherNames() {
        XCTAssertEqual(PodiumLayout.nameSize(place: 1), NameSize.podiumWinner)
        XCTAssertEqual(PodiumLayout.nameSize(place: 2), NameSize.podium)
        XCTAssertEqual(PodiumLayout.nameSize(place: 3), NameSize.podium)
    }

    func testNamesRespectTheProjectorMinimum() {
        XCTAssertTrue((1...4).allSatisfy { PodiumLayout.nameSize(place: $0) >= PublicFit.minimumNameSize })
    }
}

final class PodiumTieLayoutTests: XCTestCase {
    private func layout(_ shape: [(Int, [Int64])], photos: Set<EntryID> = []) -> [PodiumStepLayout] {
        PodiumLayout.steps(shape.map { podiumStep($0.0, cars: $0.1) }, photos: photos)
    }

    private func assertFits(_ layout: [PodiumStepLayout], file: StaticString = #filePath, line: UInt = #line) {
        let width = layout.map(\.width).reduce(0, +) + PodiumLayout.gap * max(0, layout.count - 1)
        XCTAssertLessThanOrEqual(width, PodiumLayout.contentWidth, file: file, line: line)
        for step in layout {
            XCTAssertLessThanOrEqual(
                step.height, PodiumLayout.contentHeight, "place \(step.place)", file: file, line: line)
            XCTAssertEqual(step.width, step.cars.map(\.slotWidth).reduce(0, +), file: file, line: line)
        }
    }

    func testTwoAndThreeTiedWinnersFitTheCanvasWithPhotos() {
        for tied in [2, 3] {
            let ids = (1...tied).map(Int64.init)
            let all = layout([(1, ids), (2, [20]), (3, [30])], photos: Set(ids.map(EntryID.init)))
            assertFits(all)
            XCTAssertEqual(all.first { $0.place == 1 }?.cars.count, tied)
        }
    }

    func testTiedCarsSitSideBySideWithEqualSlots() {
        let all = layout([(1, [1, 2, 3])])
        XCTAssertEqual(Set(all[0].cars.map(\.slotWidth)).count, 1)
        XCTAssertLessThanOrEqual(all[0].width, PodiumLayout.contentWidth)
    }

    func testTwoToFourStepsFitWithEveryStepTied() {
        for steps in 2...4 {
            let shape = (1...steps).map { ($0, [Int64($0) * 10, Int64($0) * 10 + 1, Int64($0) * 10 + 2]) }
            let photos = Set(shape.flatMap { $0.1 }.map(EntryID.init))
            assertFits(layout(shape, photos: photos))
        }
    }

    func testSlotsNeverExceedTheUntiedColumnWidth() {
        let all = layout([(1, [1]), (2, [2]), (3, [3])])
        XCTAssertEqual(all.map { $0.cars[0].slotWidth }, [520, 580, 520])
    }

    func testNamesKeepTheProjectorMinimumWhateverTheTie() {
        XCTAssertGreaterThanOrEqual(PodiumLayout.nameSize(place: 1), PublicFit.minimumNameSize)
        XCTAssertGreaterThanOrEqual(PodiumLayout.captionSize, PublicFit.minimumLabelSize)
        XCTAssertGreaterThanOrEqual(PodiumLayout.averageSize, PublicFit.minimumLabelSize)
    }

    func testPhotoIsFourByThreeAndNeverWiderThanItsSlot() {
        let all = layout([(1, [1, 2, 3, 4, 5, 6, 7, 8, 9])], photos: Set((1...9).map(EntryID.init)))
        for car in all[0].cars {
            let photo = car.photo!
            XCTAssertLessThanOrEqual(photo.width, car.slotWidth)
            XCTAssertEqual(photo.width * 3, photo.height * 4)
        }
    }

    func testWithoutAPhotoTheSpaceIsReclaimed() {
        let with = layout([(1, [1])], photos: [EntryID(1)])[0]
        let without = layout([(1, [1])])[0]
        XCTAssertNotNil(with.cars[0].photo)
        XCTAssertNil(without.cars[0].photo)
        XCTAssertLessThan(without.cars[0].labelHeight, with.cars[0].labelHeight)
        XCTAssertEqual(
            with.cars[0].labelHeight - without.cars[0].labelHeight, with.cars[0].photo!.height + PodiumLayout.photoGap)
    }

    func testOnlyTheCarsWithPhotosReserveRoom() {
        let step = layout([(1, [1, 2])], photos: [EntryID(1)])[0]
        XCTAssertNotNil(step.cars[0].photo)
        XCTAssertNil(step.cars[1].photo)
        XCTAssertLessThan(step.cars[1].labelHeight, step.cars[0].labelHeight)
        XCTAssertEqual(step.labelHeight, step.cars[0].labelHeight)
    }

    func testLayoutFollowsTheDisplayOrder() {
        XCTAssertEqual(layout([(1, [1]), (2, [2]), (3, [3])]).map(\.place), [2, 1, 3])
    }

    func testTiedWinnersWithLongNamesNeverTouch() {
        let names = ["Calla Willowmere", "Zeke Marshpipe"]
        let tied = PodiumStep(
            place: 1,
            cars: names.enumerated().map {
                PodiumCar(entry: EntryID(Int64($0 + 1)), racerName: $1, carNumber: nil, carName: "C", averageText: nil)
            })
        let slot = PodiumLayout.steps([tied], photos: [])[0].cars[0].slotWidth
        for name in names {
            let base = PodiumLayout.nameSize(place: 1)
            let fit = PublicFit.name(
                baseSize: base, naturalWidth: CondensedFont.measuredWidth(of: name, size: CGFloat(base), weight: 700),
                boxWidth: PodiumLayout.nameBox(slotWidth: slot))
            let rendered = min(CondensedFont.measuredWidth(of: name, size: CGFloat(fit.size), weight: 700), slot)
            XCTAssertLessThanOrEqual(rendered + 24, slot, name)
        }
    }
}
