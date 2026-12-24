import Foundation

public struct SerialSettings: Hashable, Sendable, Codable {
    public enum Parity: String, Hashable, Sendable, Codable, CaseIterable {
        case none, even, odd
    }

    public var baudRate: Int
    public var dataBits: Int
    public var parity: Parity
    public var stopBits: Int

    public init(baudRate: Int = 9600, dataBits: Int = 8, parity: Parity = .none, stopBits: Int = 1) {
        self.baudRate = baudRate
        self.dataBits = dataBits
        self.parity = parity
        self.stopBits = stopBits
    }

    private enum CodingKeys: String, CodingKey { case baudRate, dataBits, parity, stopBits }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        baudRate = try values.value(.baudRate, default: 9600)
        dataBits = try values.value(.dataBits, default: 8)
        parity = try values.value(.parity, default: .none)
        stopBits = try values.value(.stopBits, default: 1)
    }

    var summary: String {
        let letter = parity.rawValue.prefix(1).uppercased()
        return "\(baudRate) baud, \(dataBits)\(letter)\(stopBits)"
    }
}

extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, default fallback: @autoclosure () -> T) throws -> T {
        try decodeIfPresent(T.self, forKey: key) ?? fallback()
    }
}
