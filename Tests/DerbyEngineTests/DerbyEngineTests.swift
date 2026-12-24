import Testing

@testable import DerbyEngine

@Test func moduleLoads() {
    #expect(DerbyEngineModule.name == "DerbyEngine")
}
