import Testing

@testable import DerbyCore

@Suite struct WeightTests {
    @Test func truncatesPastTwoDecimalsAndPasses() throws {
        let w = try #require(Weight(parsing: "5.009"))
        #expect(w.hundredths == 500)
        #expect(w.isWithin(limit: Weight(hundredths: 500)))
    }

    @Test func overLimitFails() throws {
        let w = try #require(Weight(parsing: "5.01"))
        #expect(w.hundredths == 501)
        #expect(!w.isWithin(limit: Weight(hundredths: 500)))
    }

    @Test func wholeAndShortFractions() {
        #expect(Weight(parsing: "5")?.hundredths == 500)
        #expect(Weight(parsing: "5.0")?.hundredths == 500)
        #expect(Weight(parsing: "4.5")?.hundredths == 450)
        #expect(Weight(parsing: "4.07")?.hundredths == 407)
        #expect(Weight(parsing: ".5")?.hundredths == 50)
        #expect(Weight(parsing: "5.")?.hundredths == 500)
        #expect(Weight(parsing: " 4.25 ")?.hundredths == 425)
        #expect(Weight(parsing: "0")?.hundredths == 0)
    }

    @Test func truncatesNeverRounds() {
        #expect(Weight(parsing: "4.999")?.hundredths == 499)
        #expect(Weight(parsing: "4.995")?.hundredths == 499)
    }

    @Test func badInputIsNil() {
        for text in [
            "", " ", ".", "abc", "5.0.1", "-1", "+5", "5oz", "1,5", "٣", "5 .0", "99999999999999999999",
            "9223372036854775808", "92233720368547758.08",
        ] {
            #expect(Weight(parsing: text) == nil, "\(text)")
        }
    }

    @Test func displayText() {
        #expect(Weight(hundredths: 500).text == "5.00")
        #expect(Weight(hundredths: 407).text == "4.07")
        #expect(Weight(hundredths: 50).text == "0.50")
    }
}
