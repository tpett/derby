import Foundation

/// Cuts the byte stream into frames. Memory is bounded: a frame over `maximumFrameLength` is dropped.
public struct ProfileFramer: Sendable {
    public static let maximumFrameLength = 4096

    private enum Mode: Sendable {
        case delimited([[UInt8]])
        case fixed(Int)
        case startEnd(start: [UInt8], end: [UInt8])
    }

    private let mode: Mode
    private var buffer: [UInt8] = []
    private var discarding = false
    private var inFrame = false

    public init(framing: ProfileFraming) throws {
        switch framing.kind {
        case .delimited: mode = .delimited(try framing.terminators.map(ByteEscapes.decode))
        case .fixedLength: mode = .fixed(max(framing.length, 1))
        case .startEnd:
            mode = .startEnd(start: try ByteEscapes.decode(framing.start), end: try ByteEscapes.decode(framing.end))
        }
    }

    /// Bytes held back waiting for the rest of a frame.
    public var pendingCount: Int {
        if case .startEnd = mode { return inFrame ? buffer.count : 0 }
        return buffer.count
    }

    public mutating func clear() {
        buffer.removeAll(keepingCapacity: true)
        discarding = false
        inFrame = false
    }

    public mutating func append(_ data: Data) -> [[UInt8]] {
        var frames: [[UInt8]] = []
        for byte in data {
            switch mode {
            case .delimited(let terminators): appendDelimited(byte, terminators, &frames)
            case .fixed(let length): appendFixed(byte, length, &frames)
            case .startEnd(let start, let end): appendMarked(byte, start, end, &frames)
            }
        }
        return frames
    }

    private mutating func appendDelimited(_ byte: UInt8, _ terminators: [[UInt8]], _ frames: inout [[UInt8]]) {
        buffer.append(byte)
        if let terminator = terminators.first(where: { !$0.isEmpty && buffer.ends(with: $0) }) {
            if !discarding, buffer.count > terminator.count { frames.append(Array(buffer.dropLast(terminator.count))) }
            buffer.removeAll(keepingCapacity: true)
            discarding = false
            return
        }
        if discarding {
            let keep = (terminators.map(\.count).max() ?? 1)
            if buffer.count > keep { buffer.removeFirst(buffer.count - keep) }
        } else if buffer.count > Self.maximumFrameLength {
            discarding = true
            let keep = (terminators.map(\.count).max() ?? 1)
            buffer.removeFirst(buffer.count - keep)
        }
    }

    private mutating func appendFixed(_ byte: UInt8, _ length: Int, _ frames: inout [[UInt8]]) {
        buffer.append(byte)
        guard buffer.count >= min(length, Self.maximumFrameLength) else { return }
        frames.append(buffer)
        buffer.removeAll(keepingCapacity: true)
    }

    private mutating func appendMarked(_ byte: UInt8, _ start: [UInt8], _ end: [UInt8], _ frames: inout [[UInt8]]) {
        buffer.append(byte)
        if inFrame {
            if !end.isEmpty, buffer.ends(with: end) {
                if buffer.count > end.count { frames.append(Array(buffer.dropLast(end.count))) }
                buffer.removeAll(keepingCapacity: true)
                inFrame = false
            } else if buffer.count > Self.maximumFrameLength {
                buffer.removeAll(keepingCapacity: true)
                inFrame = false
            }
            return
        }
        if buffer.count > start.count { buffer.removeFirst(buffer.count - start.count) }
        if !start.isEmpty, buffer == start {
            buffer.removeAll(keepingCapacity: true)
            inFrame = true
        }
    }
}

extension Array where Element == UInt8 {
    fileprivate func ends(with suffix: [UInt8]) -> Bool {
        count >= suffix.count && self[(count - suffix.count)...].elementsEqual(suffix)
    }
}
