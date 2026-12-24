import Foundation

struct TemplateError: Error, Equatable {
    let message: String
}

enum TemplateElement: Hashable, Sendable {
    case literal([UInt8])
    case lane
    case time
    case place(optional: Bool)
    case whitespace(optional: Bool)
    case word(optional: Bool)
    case link
}

/// Text with `{token}` placeholders, split into pieces. Backslash escapes pass through for `ByteEscapes`.
enum TemplatePiece: Equatable {
    case text(String)
    case token(String)

    static func split(_ text: String) throws -> [TemplatePiece] {
        var pieces: [TemplatePiece] = []
        var literal = ""
        var characters = text.makeIterator()
        while let character = characters.next() {
            switch character {
            case "\\":
                literal.append(character)
                if let next = characters.next() { literal.append(next) }
            case "{":
                var name = ""
                var closed = false
                while let inner = characters.next() {
                    if inner == "}" {
                        closed = true
                        break
                    }
                    name.append(inner)
                }
                guard closed else { throw TemplateError(message: "A { has no closing }.") }
                if !literal.isEmpty { pieces.append(.text(literal)) }
                literal = ""
                pieces.append(.token(name))
            case "}":
                throw TemplateError(message: "A } has no opening {. Write \\} for a literal brace.")
            default:
                literal.append(character)
            }
        }
        if !literal.isEmpty { pieces.append(.text(literal)) }
        return pieces
    }
}

struct ParsedTemplate: Hashable, Sendable {
    static let maximumCharacters = 200
    static let maximumParts = 32
    static let tokenList = "{lane}, {time}, {place}, {place?}, {ws}, {ws?}, {word}, {word?} or {link}"

    let elements: [TemplateElement]

    init(parsing text: String) throws {
        guard text.count <= Self.maximumCharacters else {
            throw TemplateError(message: "A template can be at most \(Self.maximumCharacters) characters.")
        }
        var elements: [TemplateElement] = []
        for piece in try TemplatePiece.split(text) {
            switch piece {
            case .text(let literal):
                do { elements.append(.literal(try ByteEscapes.decode(literal))) } catch let error as ByteEscapeError {
                    throw TemplateError(message: error.message)
                }
            case .token(let name):
                elements.append(try Self.element(named: name))
            }
        }
        guard elements.count <= Self.maximumParts else {
            throw TemplateError(message: "A template can have at most \(Self.maximumParts) parts.")
        }
        self.elements = elements
    }

    private static func element(named name: String) throws -> TemplateElement {
        switch name {
        case "lane": return .lane
        case "time": return .time
        case "place": return .place(optional: false)
        case "place?": return .place(optional: true)
        case "ws": return .whitespace(optional: false)
        case "ws?": return .whitespace(optional: true)
        case "word": return .word(optional: false)
        case "word?": return .word(optional: true)
        case "link": return .link
        default: throw TemplateError(message: "Unknown token {\(name)}. Use \(tokenList).")
        }
    }

    func count(of target: (TemplateElement) -> Bool) -> Int { elements.filter(target).count }
}

extension FrameFailure {
    init(_ position: Int, expected description: String, in bytes: [UInt8], end: Int, between: Bool = false) {
        let found = position < end ? "found \(Self.describe(bytes[position]))" : "the line ended"
        self.init(
            column: position + 1,
            message: "Expected \(description)\(between ? " between results" : "") but \(found).")
    }

    private static func describe(_ byte: UInt8) -> String {
        byte == 0x20 ? "a space" : "`\(ByteEscapes.encode([byte]))`"
    }
}
