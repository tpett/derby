import Testing

@testable import DerbyStore

@Test func moduleLoads() {
    #expect(DerbyStoreModule.name == "DerbyStore")
}
