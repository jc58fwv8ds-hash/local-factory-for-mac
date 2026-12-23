import Foundation

/// A schema written out with its fields in the order they are declared in (2026-12-24: `JSONEncoder` puts the keys of an
/// object in another order in every process, and a server that builds its grammar from the schema makes the model write the
/// fields in that order: after one launch a plan named the file and then what to do there, after the next the reverse, and
/// the same question at temperature 0 was answered differently).
enum InferenceSchemaText {
    static func text(of value: Any) throws -> String {
        switch value {
        case let value as String: return quoted(value)
        case let value as Bool: return value ? "true" : "false"
        case let value as Int: return String(value)
        default: break
        }
        let mirror = Mirror(reflecting: value)
        switch mirror.displayStyle {
        case .collection:
            return "[" + (try mirror.children.map { try text(of: $0.value) }).joined(separator: ",") + "]"
        case .struct:
            return "{" + (try mirror.children.compactMap { child in
                try some(child.value).map { quoted(child.label ?? "") + ":" + (try text(of: $0)) }
            }).joined(separator: ",") + "}"
        default:
            throw EncodingError.invalidValue(value, .init(codingPath: [], debugDescription: "No part of a schema: \(type(of: value))"))
        }
    }

    /// An optional that is empty is left out, as `JSONEncoder` does.
    private static func some(_ value: Any) -> Any? {
        let mirror = Mirror(reflecting: value)
        return mirror.displayStyle == .optional ? mirror.children.first?.value : value
    }

    private static func quoted(_ text: String) -> String {
        let data = try? JSONEncoder().encode(text)
        return data.map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }
}
