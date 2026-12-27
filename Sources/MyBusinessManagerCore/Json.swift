// JSON as the data folder holds it: every file is plain JSON a person can open, with the keys in a steady order.
// Foundation's own reader forgets the order of keys, so this file has a small reader that keeps it and a writer
// that lays a file out the way the web version did (two spaces, one key per line, a line break at the end).
import Foundation

/// An object whose keys stay in the order they were read or set.
public struct JSONObject: Equatable {
    public private(set) var keys: [String] = []
    private var values: [String: JSONValue] = [:]

    public init() {}
    public init(_ pairs: [(String, JSONValue)]) { for (k, v) in pairs { self[k] = v } }

    public subscript(key: String) -> JSONValue? {
        get { values[key] }
        set {
            if let newValue {
                if values[key] == nil { keys.append(key) }
                values[key] = newValue
            } else if values[key] != nil {
                values[key] = nil
                keys.removeAll { $0 == key }
            }
        }
    }
    public var isEmpty: Bool { keys.isEmpty }
    public var pairs: [(String, JSONValue)] { keys.map { ($0, values[$0]!) } }

    /// This row laid over the one that was in the file: every key this row has is set, and a key only the old
    /// row has is KEPT, in its place. For saving a thing that was read into the app's own type and written
    /// back: the type knows only the keys the app uses, and building the row afresh dropped the others (a
    /// field of the web version's, something added by hand).
    public func over(_ old: JSONObject) -> JSONObject {
        var out = old
        for (key, value) in pairs { out[key] = value }
        return out
    }
}

public enum JSONValue: Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object(JSONObject)

    public var string: String? { if case .string(let s) = self { return s }; return nil }
    public var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    public var int: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d) where d == d.rounded() && abs(d) < 9e15: return Int(d)
        default: return nil
        }
    }
    public var double: Double? {
        switch self {
        case .int(let i): return Double(i)
        case .double(let d): return d
        default: return nil
        }
    }
    public var array: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
    public var object: JSONObject? { if case .object(let o) = self { return o }; return nil }
    public var isNull: Bool { self == .null }
    public subscript(key: String) -> JSONValue? { object?[key] }

    public static func object(_ pairs: [(String, JSONValue)]) -> JSONValue { .object(JSONObject(pairs)) }
    /// A string, or null when there is none.
    public static func optional(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
}

public struct JSONError: Error, CustomStringConvertible, Equatable {
    public let message: String
    public var description: String { message }
}

public enum JSON {
    // MARK: reading

    public static func parse(_ data: Data) throws -> JSONValue {
        var reader = Reader(bytes: [UInt8](data))
        // a file saved by some editors starts with a byte-order mark
        if reader.bytes.starts(with: [0xEF, 0xBB, 0xBF]) { reader.at = 3 }
        reader.skipSpace()
        let value = try reader.value(depth: 0)
        reader.skipSpace()
        guard reader.at == reader.bytes.count else { throw reader.fail("there is more text after the end") }
        return value
    }

    public static func parse(_ text: String) throws -> JSONValue { try parse(Data(text.utf8)) }

    private struct Reader {
        let bytes: [UInt8]
        var at = 0
        init(bytes: [UInt8]) { self.bytes = bytes }

        func fail(_ what: String) -> JSONError {
            let line = bytes[..<min(at, bytes.count)].reduce(1) { $1 == 0x0A ? $0 + 1 : $0 }
            return JSONError(message: "Line \(line): \(what).")
        }
        mutating func skipSpace() {
            while at < bytes.count, bytes[at] == 0x20 || bytes[at] == 0x0A || bytes[at] == 0x0D || bytes[at] == 0x09 { at += 1 }
        }
        mutating func value(depth: Int) throws -> JSONValue {
            guard depth < 200 else { throw fail("the file is nested too deeply") }
            guard at < bytes.count else { throw fail("the file ends too soon") }
            switch bytes[at] {
            case UInt8(ascii: "{"):
                at += 1
                var object = JSONObject()
                skipSpace()
                if at < bytes.count, bytes[at] == UInt8(ascii: "}") { at += 1; return .object(object) }
                while true {
                    skipSpace()
                    guard at < bytes.count, bytes[at] == UInt8(ascii: "\"") else { throw fail("a name in quotes was expected") }
                    let key = try string()
                    skipSpace()
                    guard at < bytes.count, bytes[at] == UInt8(ascii: ":") else { throw fail("a colon was expected after \"\(key)\"") }
                    at += 1
                    skipSpace()
                    // (twice in one object: only one could be kept, and the next save would drop the other for good)
                    if object[key] != nil { throw fail("the key \"\(key)\" is there twice in one entry") }
                    object[key] = try value(depth: depth + 1)
                    skipSpace()
                    guard at < bytes.count else { throw fail("the file ends too soon") }
                    if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
                    if bytes[at] == UInt8(ascii: "}") { at += 1; return .object(object) }
                    throw fail("a comma or } was expected")
                }
            case UInt8(ascii: "["):
                at += 1
                var items: [JSONValue] = []
                skipSpace()
                if at < bytes.count, bytes[at] == UInt8(ascii: "]") { at += 1; return .array(items) }
                while true {
                    skipSpace()
                    items.append(try value(depth: depth + 1))
                    skipSpace()
                    guard at < bytes.count else { throw fail("the file ends too soon") }
                    if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
                    if bytes[at] == UInt8(ascii: "]") { at += 1; return .array(items) }
                    throw fail("a comma or ] was expected")
                }
            case UInt8(ascii: "\""):
                return .string(try string())
            case UInt8(ascii: "t"):
                try word("true"); return .bool(true)
            case UInt8(ascii: "f"):
                try word("false"); return .bool(false)
            case UInt8(ascii: "n"):
                try word("null"); return .null
            default:
                return try number()
            }
        }
        /// -? (0 | 1-9 digits) (. digits)? ((e|E) (+|-)? digits)?
        static func isNumber(_ b: ArraySlice<UInt8>) -> Bool {
            var i = b.startIndex
            func digit(_ at: Int) -> Bool { at < b.endIndex && b[at] >= 0x30 && b[at] <= 0x39 }
            if i < b.endIndex, b[i] == UInt8(ascii: "-") { i += 1 }
            guard digit(i) else { return false }
            if b[i] == 0x30 { i += 1 } else { while digit(i) { i += 1 } }
            if i < b.endIndex, b[i] == UInt8(ascii: ".") {
                i += 1
                guard digit(i) else { return false }
                while digit(i) { i += 1 }
            }
            if i < b.endIndex, b[i] == UInt8(ascii: "e") || b[i] == UInt8(ascii: "E") {
                i += 1
                if i < b.endIndex, b[i] == UInt8(ascii: "+") || b[i] == UInt8(ascii: "-") { i += 1 }
                guard digit(i) else { return false }
                while digit(i) { i += 1 }
            }
            return i == b.endIndex
        }
        mutating func word(_ w: String) throws {
            let want = [UInt8](w.utf8)
            guard at + want.count <= bytes.count, Array(bytes[at..<(at + want.count)]) == want else { throw fail("an unexpected word") }
            at += want.count
        }
        mutating func number() throws -> JSONValue {
            let start = at
            var whole = true
            while at < bytes.count {
                let b = bytes[at]
                if b == UInt8(ascii: ".") || b == UInt8(ascii: "e") || b == UInt8(ascii: "E") { whole = false }
                else if !(b == UInt8(ascii: "-") || b == UInt8(ascii: "+") || (b >= 0x30 && b <= 0x39)) { break }
                at += 1
            }
            guard at > start, let text = String(bytes: bytes[start..<at], encoding: .utf8) else { throw fail("an unexpected character") }
            // a number as the format has it: -12, 0.5, 1e6. Not "1.", ".5", "+1" or "007": another program would
            // refuse the file for those, so it is said here, with the line, instead of being let through
            guard Reader.isNumber(bytes[start..<at]) else { throw fail("\"\(text)\" is not a number as a file may hold it") }
            if whole {
                // (a whole number too large is not turned into a decimal: its last digits would be lost)
                guard let i = Int(text) else { throw fail("\"\(text)\" is a whole number too large to keep exactly") }
                return .int(i)
            }
            if let d = Double(text), d.isFinite { return .double(d) }
            throw fail("\"\(text)\" is not a number")
        }
        mutating func string() throws -> String {
            at += 1 // the opening quote
            var out: [UInt8] = []
            while true {
                guard at < bytes.count else { throw fail("a piece of text has no closing quote") }
                let b = bytes[at]
                if b == UInt8(ascii: "\"") { at += 1; break }
                if b == UInt8(ascii: "\\") {
                    at += 1
                    guard at < bytes.count else { throw fail("a piece of text has no closing quote") }
                    let e = bytes[at]
                    at += 1
                    switch e {
                    case UInt8(ascii: "n"): out.append(0x0A)
                    case UInt8(ascii: "t"): out.append(0x09)
                    case UInt8(ascii: "r"): out.append(0x0D)
                    case UInt8(ascii: "b"): out.append(0x08)
                    case UInt8(ascii: "f"): out.append(0x0C)
                    case UInt8(ascii: "u"):
                        var unit = try hex4()
                        var scalar: Unicode.Scalar?
                        if unit >= 0xD800, unit <= 0xDBFF, at + 1 < bytes.count, bytes[at] == UInt8(ascii: "\\"), bytes[at + 1] == UInt8(ascii: "u") {
                            at += 2
                            let low = try hex4()
                            if low >= 0xDC00, low <= 0xDFFF {
                                scalar = Unicode.Scalar(0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00))
                            } else { unit = low }
                        }
                        let s = scalar ?? Unicode.Scalar(unit) ?? "\u{FFFD}"
                        out.append(contentsOf: Array(String(Character(s)).utf8))
                    default: out.append(e) // \" \\ \/
                    }
                    continue
                }
                out.append(b)
                at += 1
            }
            return String(decoding: out, as: UTF8.self)
        }
        mutating func hex4() throws -> UInt32 {
            guard at + 4 <= bytes.count, let text = String(bytes: bytes[at..<(at + 4)], encoding: .utf8), let v = UInt32(text, radix: 16) else {
                throw fail("a \\u mark is not followed by four hex digits")
            }
            at += 4
            return v
        }
    }

    // MARK: writing

    /// The text of a file: two spaces of indentation, one key or item per line, and a line break at the end.
    public static func text(_ value: JSONValue) -> String {
        var out = ""
        write(value, indent: 0, into: &out)
        out += "\n"
        return out
    }
    public static func data(_ value: JSONValue) -> Data { Data(text(value).utf8) }

    /// On one line with no spaces: what is sent to a service, where every character counts.
    public static func compact(_ value: JSONValue) -> String {
        switch value {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .int(let i): return String(i)
        case .double(let d): return number(d)
        case .string(let s): return quoted(s)
        case .array(let items): return "[" + items.map(compact).joined(separator: ",") + "]"
        case .object(let object): return "{" + object.pairs.map { quoted($0.0) + ":" + compact($0.1) }.joined(separator: ",") + "}"
        }
    }

    private static func write(_ value: JSONValue, indent: Int, into out: inout String) {
        switch value {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .int(let i): out += String(i)
        case .double(let d): out += number(d)
        case .string(let s): out += quoted(s)
        case .array(let items):
            if items.isEmpty { out += "[]"; return }
            let pad = String(repeating: "  ", count: indent + 1)
            out += "[\n"
            for (i, item) in items.enumerated() {
                out += pad
                write(item, indent: indent + 1, into: &out)
                out += i == items.count - 1 ? "\n" : ",\n"
            }
            out += String(repeating: "  ", count: indent) + "]"
        case .object(let object):
            if object.isEmpty { out += "{}"; return }
            let pad = String(repeating: "  ", count: indent + 1)
            out += "{\n"
            let pairs = object.pairs
            for (i, pair) in pairs.enumerated() {
                out += pad + quoted(pair.0) + ": "
                write(pair.1, indent: indent + 1, into: &out)
                out += i == pairs.count - 1 ? "\n" : ",\n"
            }
            out += String(repeating: "  ", count: indent) + "}"
        }
    }

    /// 12.5 stays 12.5, a whole number is written without ".0", and something that is not a number becomes null.
    static func number(_ d: Double) -> String {
        guard d.isFinite else { return "null" }
        if d == d.rounded(), abs(d) < 1e15 { return String(Int(d)) }
        return "\(d)"
    }

    static func quoted(_ s: String) -> String {
        var out = "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value < 0x20 { out += String(format: "\\u%04x", scalar.value) } else { out.unicodeScalars.append(scalar) }
            }
        }
        return out + "\""
    }
}
