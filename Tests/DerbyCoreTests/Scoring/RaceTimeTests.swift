import Testing

@testable import DerbyCore

@Suite struct RaceTimeTests {
    @Test(arguments: [
        ("3", 3_000_000), ("3.0412", 3_041_200), ("3.041234", 3_041_234), (" 4.5 ", 4_500_000),
        (".5", 500_000), ("3.", 3_000_000), ("0.000001", 1), ("999.999999", 999_999_999),
    ])
    func parsesDecimalSecondsExactly(text: String, microseconds: Int) {
        #expect(RaceTime(parsing: text)?.microseconds == microseconds)
    }

    @Test func digitsPastTheSixthDecimalAreTruncatedNeverRounded() {
        #expect(RaceTime(parsing: "3.0412349")?.microseconds == 3_041_234)
        #expect(RaceTime(parsing: "3.0000009")?.microseconds == 3_000_000)
    }

    @Test(arguments: [
        "", " ", ".", "abc", "3.0.1", "-3", "+3", "3s", "1e3", "3,5", "0", "0.0000009", "1000",
        "99999999999999999999",
    ])
    func rejectsAnythingThatIsNotAPositiveReasonableTime(text: String) {
        #expect(RaceTime(parsing: text) == nil)
    }
}
