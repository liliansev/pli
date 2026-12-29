import Foundation

/// Une valeur JSON quelconque : ce qu'une IA envoie n'a pas de forme connue d'avance.
public enum JSON: Hashable, Sendable {
    case null, bool(Bool), int(Int), double(Double), string(String), array([JSON]), object([String: JSON])

    public subscript(_ key: String) -> JSON? { if case .object(let values) = self { values[key] } else { nil } }
    public var text: String? { if case .string(let value) = self { value } else { nil } }
    public var list: [JSON]? { if case .array(let values) = self { values } else { nil } }
    /// Certaines IA écrivent leurs nombres entre guillemets.
    public var number: Int? {
        switch self {
        case .int(let value): value
        case .double(let value): Int(exactly: value.rounded())
        case .string(let value): Int(value)
        default: nil
        }
    }

    public static func read(_ data: Data) -> JSON? { try? JSONDecoder().decode(JSON.self, from: data) }
    /// Sur une seule ligne : c'est ainsi que les messages se séparent.
    public var data: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)) ?? Data("null".utf8)
    }
}

extension JSON: Codable {
    public init(from decoder: any Decoder) throws {
        let one = try decoder.singleValueContainer()
        if one.decodeNil() { self = .null }
        else if let value = try? one.decode(Bool.self) { self = .bool(value) }
        else if let value = try? one.decode(Int.self) { self = .int(value) }
        else if let value = try? one.decode(Double.self) { self = .double(value) }
        else if let value = try? one.decode(String.self) { self = .string(value) }
        else if let value = try? one.decode([JSON].self) { self = .array(value) }
        else { self = .object(try one.decode([String: JSON].self)) }
    }
    public func encode(to encoder: any Encoder) throws {
        var one = encoder.singleValueContainer()
        switch self {
        case .null: try one.encodeNil()
        case .bool(let value): try one.encode(value)
        case .int(let value): try one.encode(value)
        case .double(let value): try one.encode(value)
        case .string(let value): try one.encode(value)
        case .array(let value): try one.encode(value)
        case .object(let value): try one.encode(value)
        }
    }
}

extension JSON: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int) { self = .int(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(arrayLiteral values: JSON...) { self = .array(values) }
    public init(dictionaryLiteral values: (String, JSON)...) { self = .object(Dictionary(values, uniquingKeysWith: { $1 })) }
}
