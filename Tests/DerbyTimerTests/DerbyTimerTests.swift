import Testing

@testable import DerbyTimer

@Test func moduleLoads() {
    #expect(DerbyTimerModule.name == "DerbyTimer")
}
