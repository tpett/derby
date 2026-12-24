import Testing

@testable import DerbyCore

@Test func moduleLoads() {
    #expect(DerbyCoreModule.name == "DerbyCore")
}
