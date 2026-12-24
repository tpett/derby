import Testing

@testable import DerbyCore

struct DisplayInstantTests {
    @Test(arguments: [Int64.min, -5, 0, 5, Int64.max - 1, Int64.max])
    func hugeSecondsSaturateFromAnyOrigin(origin: Int64) {
        let start = DisplayInstant(microseconds: origin)
        #expect(start.adding(seconds: Int.max).microseconds == Int64.max)
    }

    @Test func aSumThatFitsIsExactFromANegativeOrigin() {
        #expect(DisplayInstant(microseconds: -1_000_000).adding(seconds: 1).microseconds == 0)
        #expect(
            DisplayInstant(microseconds: Int64.min).adding(seconds: 9_223_372_036_854)
                .microseconds == -775_808)
    }

    @Test func aSumJustPastTheTopSaturates() {
        let start = DisplayInstant(microseconds: Int64.min)
        #expect(start.adding(seconds: 18_446_744_073_710).microseconds == Int64.max)
        #expect(start.adding(seconds: 18_446_744_073_709).microseconds == 9_223_372_036_854_224_192)
    }

    @Test func negativeSecondsCountAsZero() {
        #expect(DisplayInstant(microseconds: 7).adding(seconds: -9).microseconds == 7)
    }
}
