import Foundation

/// Minimal JSON model that keeps key order and the original spelling of strings and numbers,
/// so editing a settings file does not reshuffle or rewrite entries that belong to others.
public indirect enum JSON: Equatable {
    case object([Pair])
    case array([JSON])
    case string(raw: String)
    case literal(String)

    public struct Pair: Equatable {
        public var rawKey: String
        public var value: JSON
        public var key: String { JSON.unquote(rawKey) }
        public init(_ key: String, _ value: JSON) { rawKey = JSON.quote(key); self.value = value }
        init(raw: String, value: JSON) { rawKey = raw; self.value = value }
    }

    public static func str(_ s: String) -> JSON { .string(raw: quote(s)) }

    public var stringValue: String? {
        if case .string(let raw) = self { return JSON.unquote(raw) }
        return nil
    }
    public var arrayValue: [JSON]? { if case .array(let a) = self { return a }; return nil }
    public var pairs: [Pair]? { if case .object(let p) = self { return p }; return nil }

    public subscript(key: String) -> JSON? {
        get { pairs?.first { $0.key == key }?.value }
        set {
            guard var p = pairs else { return }
            if let i = p.firstIndex(where: { $0.key == key }) {
                if let v = newValue { p[i].value = v } else { p.remove(at: i) }
            } else if let v = newValue {
                p.append(Pair(key, v))
            }
            self = .object(p)
        }
    }

    static func quote(_ s: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: [s], options: [.withoutEscapingSlashes])
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }
    static func unquote(_ raw: String) -> String {
        ((try? JSONSerialization.jsonObject(with: Data("[\(raw)]".utf8))) as? [String])?.first ?? ""
    }

    public struct ParseError: Error {}

    public static func parse(_ data: Data) throws -> JSON {
        // Validate with Foundation first; the scanner below can then assume well-formed input.
        _ = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        var i = 0
        let b = [UInt8](data)
        if b.starts(with: [0xEF, 0xBB, 0xBF]) { i = 3 }
        func ws() { while i < b.count, b[i] == 32 || b[i] == 9 || b[i] == 10 || b[i] == 13 { i += 1 } }
        func rawString() throws -> String {
            let start = i
            i += 1
            while i < b.count {
                if b[i] == UInt8(ascii: "\\") { i += 2; continue }
                if b[i] == UInt8(ascii: "\"") { i += 1; return String(decoding: b[start..<i], as: UTF8.self) }
                i += 1
            }
            throw ParseError()
        }
        func value() throws -> JSON {
            ws()
            guard i < b.count else { throw ParseError() }
            switch b[i] {
            case UInt8(ascii: "{"):
                i += 1
                var pairs: [Pair] = []
                while true {
                    ws()
                    if b[i] == UInt8(ascii: "}") { i += 1; return .object(pairs) }
                    if b[i] == UInt8(ascii: ",") { i += 1; continue }
                    let key = try rawString()
                    ws(); i += 1 // colon
                    pairs.append(Pair(raw: key, value: try value()))
                }
            case UInt8(ascii: "["):
                i += 1
                var items: [JSON] = []
                while true {
                    ws()
                    if b[i] == UInt8(ascii: "]") { i += 1; return .array(items) }
                    if b[i] == UInt8(ascii: ",") { i += 1; continue }
                    items.append(try value())
                }
            case UInt8(ascii: "\""):
                return .string(raw: try rawString())
            default:
                let start = i
                while i < b.count, !",]} \n\r\t".utf8.contains(b[i]) { i += 1 }
                return .literal(String(decoding: b[start..<i], as: UTF8.self))
            }
        }
        return try value()
    }

    public func serialized(indent: Int = 0) -> String {
        let pad = String(repeating: "  ", count: indent + 1)
        let end = String(repeating: "  ", count: indent)
        switch self {
        case .literal(let l): return l
        case .string(let raw): return raw
        case .array(let a):
            if a.isEmpty { return "[]" }
            return "[\n" + a.map { pad + $0.serialized(indent: indent + 1) }.joined(separator: ",\n") + "\n\(end)]"
        case .object(let p):
            if p.isEmpty { return "{}" }
            return "{\n" + p.map { "\(pad)\($0.rawKey): \($0.value.serialized(indent: indent + 1))" }.joined(separator: ",\n") + "\n\(end)}"
        }
    }
}
