import Foundation

@dynamicMemberLookup
public enum JSON: Equatable, Sendable {
  case null
  case bool(Bool)
  case number(Double)
  case string(String)
  case array([JSON])
  case object(JSONObject)

  public init(_ v: Double?) { self = v.map { .number($0) } ?? .null }
  public init(_ v: Int?) { self = v.map { .number(Double($0)) } ?? .null }
  public init(_ v: Int64?) { self = v.map { .number(Double($0)) } ?? .null }
  public init(_ v: Int32?) { self = v.map { .number(Double($0)) } ?? .null }
  public init(_ v: String?) { self = v.map { .string($0) } ?? .null }
  public init(_ v: Bool?) { self = v.map { .bool($0) } ?? .null }
  public init(_ v: [JSON]) { self = .array(v) }
  public init(_ v: JSONObject) { self = .object(v) }
  public init(_ pairs: [(String, JSON)]) { self = .object(JSONObject(pairs)) }
  public init(_ v: [String]) { self = .array(v.map { .string($0) }) }
  public init(_ v: [Double]) { self = .array(v.map { .number($0) }) }
  public init(_ v: [Int]) { self = .array(v.map { .number(Double($0)) }) }

  public static let emptyObject = JSON.object(JSONObject())
  public static let emptyArray = JSON.array([])

  public subscript(key: String) -> JSON {
    get {
      if case .object(let o) = self { return o[key] ?? .null }
      if case .array(let a) = self, key == "length" { return .number(Double(a.count)) }
      if case .string(let s) = self, key == "length" { return .number(Double(s.utf16.count)) }
      return .null
    }
    set {
      var o: JSONObject
      if case .object(let x) = self { o = x } else { o = JSONObject() }
      o[key] = newValue
      self = .object(o)
    }
  }

  public subscript(index: Int) -> JSON {
    get {
      guard case .array(let a) = self, index >= 0, index < a.count else { return .null }
      return a[index]
    }
    set {
      guard case .array(var a) = self else { return }
      if index >= 0 && index < a.count { a[index] = newValue } else if index == a.count { a.append(newValue) }
      self = .array(a)
    }
  }

  public subscript(dynamicMember key: String) -> JSON {
    get { self[key] }
    set { self[key] = newValue }
  }

  public func has(_ key: String) -> Bool {
    if case .object(let o) = self { return o.has(key) }
    return false
  }

  public mutating func remove(_ key: String) {
    guard case .object(var o) = self else { return }
    o[key] = nil
    self = .object(o)
  }

  public mutating func append(_ v: JSON) {
    if case .array(var a) = self { a.append(v); self = .array(a) } else if case .null = self { self = .array([v]) }
  }

  public var keys: [String] {
    if case .object(let o) = self { return o.keys }
    return []
  }

  public var entries: [(key: String, value: JSON)] {
    if case .object(let o) = self { return o.entries }
    return []
  }

  public var asDouble: Double? { if case .number(let d) = self { return d }; return nil }
  public var asInt: Int? {
    if case .number(let d) = self, d.isFinite, abs(d) < 9.2e18 { return Int(d) }
    return nil
  }
  public var asString: String? { if case .string(let s) = self { return s }; return nil }
  public var asBool: Bool? { if case .bool(let b) = self { return b }; return nil }
  public var asArray: [JSON]? { if case .array(let a) = self { return a }; return nil }
  public var asObject: JSONObject? { if case .object(let o) = self { return o }; return nil }
  public var isNull: Bool { if case .null = self { return true }; return false }
  public var isObject: Bool { if case .object = self { return true }; return false }
  public var isArray: Bool { if case .array = self { return true }; return false }
  public var isNumber: Bool { if case .number = self { return true }; return false }
  public var isString: Bool { if case .string = self { return true }; return false }

  public var truthy: Bool {
    switch self {
    case .null: return false
    case .bool(let b): return b
    case .number(let d): return d != 0 && !d.isNaN
    case .string(let s): return !s.isEmpty
    case .array, .object: return true
    }
  }

  public var array: [JSON] { asArray ?? [] }

  public var jsNum: Double {
    switch self {
    case .null: return 0
    case .bool(let b): return b ? 1 : 0
    case .number(let d): return d
    case .string(let s):
      let t = s.jsTrim
      if t.isEmpty { return 0 }
      return Double(t) ?? .nan
    case .array(let a): return a.isEmpty ? 0 : a.count == 1 ? a[0].jsNum : .nan
    case .object: return .nan
    }
  }

  public func or(_ other: JSON) -> JSON { isNull ? other : self }
  public func orIfFalsy(_ other: JSON) -> JSON { truthy ? self : other }

  public var jsText: String {
    switch self {
    case .null: return "null"
    case .bool(let b): return b ? "true" : "false"
    case .number(let d): return jsNumber(d)
    case .string(let s): return s
    case .array(let a): return a.map { $0.isNull ? "" : $0.jsText }.joined(separator: ",")
    case .object: return "[object Object]"
    }
  }

  public func stringify(_ indent: Int = 0) -> String {
    var out = ""
    write(into: &out, indent: indent, level: 0)
    return out
  }

  private func write(into out: inout String, indent: Int, level: Int) {
    switch self {
    case .null: out += "null"
    case .bool(let b): out += b ? "true" : "false"
    case .number(let d): out += d.isFinite ? jsNumber(d) : "null"
    case .string(let s): out += jsonQuote(s)
    case .array(let a):
      if a.isEmpty { out += "[]"; return }
      out += "["
      for (i, v) in a.enumerated() {
        if i > 0 { out += "," }
        if indent > 0 { out += "\n" + String(repeating: " ", count: indent * (level + 1)) }
        v.write(into: &out, indent: indent, level: level + 1)
      }
      if indent > 0 { out += "\n" + String(repeating: " ", count: indent * level) }
      out += "]"
    case .object(let o):
      if o.isEmpty { out += "{}"; return }
      out += "{"
      for (i, kv) in o.entries.enumerated() {
        if i > 0 { out += "," }
        if indent > 0 { out += "\n" + String(repeating: " ", count: indent * (level + 1)) }
        out += jsonQuote(kv.key)
        out += indent > 0 ? ": " : ":"
        kv.value.write(into: &out, indent: indent, level: level + 1)
      }
      if indent > 0 { out += "\n" + String(repeating: " ", count: indent * level) }
      out += "}"
    }
  }

  public static func parse(_ text: String) throws -> JSON {
    var p = JSONParser(Array(text.utf8))
    return try p.parseDocument()
  }

  public static func parse(_ data: Data) throws -> JSON {
    var p = JSONParser(Array(data))
    return try p.parseDocument()
  }
}

extension JSON: CustomStringConvertible {
  public var description: String { jsText }
}

extension JSON: ExpressibleByNilLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral,
  ExpressibleByStringLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
  public init(nilLiteral: ()) { self = .null }
  public init(booleanLiteral v: Bool) { self = .bool(v) }
  public init(integerLiteral v: Int) { self = .number(Double(v)) }
  public init(floatLiteral v: Double) { self = .number(v) }
  public init(stringLiteral v: String) { self = .string(v) }
  public init(arrayLiteral elements: JSON...) { self = .array(elements) }
  public init(dictionaryLiteral elements: (String, JSON)...) { self = .object(JSONObject(elements)) }
}

public struct JSONObject: Equatable, Sendable, Sequence {
  private var order: [String] = []
  private var values: [String: JSON] = [:]

  public init() {}
  public init(_ pairs: [(String, JSON)]) { for (k, v) in pairs { self[k] = v } }

  public subscript(key: String) -> JSON? {
    get { values[key] }
    set {
      if let v = newValue {
        if values.updateValue(v, forKey: key) == nil { order.append(key) }
      } else if values.removeValue(forKey: key) != nil {
        order.removeAll { $0 == key }
      }
    }
  }

  public func has(_ key: String) -> Bool { values[key] != nil }
  public var count: Int { order.count }
  public var isEmpty: Bool { order.isEmpty }

  public var keys: [String] {
    let idx = order.filter(isArrayIndex)
    if idx.isEmpty { return order }
    return idx.sorted { UInt64($0)! < UInt64($1)! } + order.filter { !isArrayIndex($0) }
  }

  public var entries: [(key: String, value: JSON)] { keys.map { ($0, values[$0]!) } }

  public func makeIterator() -> IndexingIterator<[(key: String, value: JSON)]> { entries.makeIterator() }

  public static func == (a: JSONObject, b: JSONObject) -> Bool { a.values == b.values }
}

func isArrayIndex(_ k: String) -> Bool {
  guard let f = k.utf8.first, k.utf8.count <= 10 else { return false }
  if f == UInt8(ascii: "0") { return k.utf8.count == 1 }
  guard k.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }), let v = UInt64(k) else { return false }
  return v < 4294967295
}

public func jsonQuote(_ s: String) -> String {
  var out = [UInt8]()
  out.reserveCapacity(s.utf8.count + 16)
  out.append(UInt8(ascii: "\""))
  for b in s.utf8 {
    switch b {
    case UInt8(ascii: "\""): out += "\\\"".utf8
    case UInt8(ascii: "\\"): out += "\\\\".utf8
    case 0x0A: out += "\\n".utf8
    case 0x0D: out += "\\r".utf8
    case 0x09: out += "\\t".utf8
    case 0x08: out += "\\b".utf8
    case 0x0C: out += "\\f".utf8
    case 0..<0x20: out += "\\u00\(b < 16 ? "0" : "")\(String(b, radix: 16))".utf8
    default: out.append(b)
    }
  }
  out.append(UInt8(ascii: "\""))
  return String(decoding: out, as: UTF8.self)
}

public struct JSONError: Error, CustomStringConvertible {
  public let message: String
  public init(message: String) { self.message = message }
  public var description: String { message }
}

struct JSONParser {
  let b: [UInt8]
  var i = 0
  init(_ bytes: [UInt8]) { b = bytes }

  mutating func parseDocument() throws -> JSON {
    if b.starts(with: [0xEF, 0xBB, 0xBF]) { throw fail("Unexpected token") }
    skip()
    let v = try value()
    skip()
    if i < b.count { throw fail("Unexpected non-whitespace character after JSON") }
    return v
  }

  func fail(_ what: String) -> JSONError {
    i >= b.count ? JSONError(message: "Unexpected end of JSON input") : JSONError(message: "\(what) in JSON at position \(i)")
  }

  mutating func skip() {
    while i < b.count, b[i] == 0x20 || b[i] == 0x09 || b[i] == 0x0A || b[i] == 0x0D { i += 1 }
  }

  mutating func value() throws -> JSON {
    guard i < b.count else { throw fail("") }
    switch b[i] {
    case UInt8(ascii: "{"):
      i += 1
      var o = JSONObject()
      skip()
      if i < b.count, b[i] == UInt8(ascii: "}") { i += 1; return .object(o) }
      while true {
        skip()
        guard i < b.count, b[i] == UInt8(ascii: "\"") else { throw fail("Expected property name or '}'") }
        let k = try string()
        skip()
        guard i < b.count, b[i] == UInt8(ascii: ":") else { throw fail("Expected ':' after property name") }
        i += 1
        skip()
        o[k] = try value()
        skip()
        guard i < b.count else { throw fail("") }
        if b[i] == UInt8(ascii: ",") { i += 1; continue }
        if b[i] == UInt8(ascii: "}") { i += 1; return .object(o) }
        throw fail("Expected ',' or '}' after property value")
      }
    case UInt8(ascii: "["):
      i += 1
      var a: [JSON] = []
      skip()
      if i < b.count, b[i] == UInt8(ascii: "]") { i += 1; return .array(a) }
      while true {
        skip()
        a.append(try value())
        skip()
        guard i < b.count else { throw fail("") }
        if b[i] == UInt8(ascii: ",") { i += 1; continue }
        if b[i] == UInt8(ascii: "]") { i += 1; return .array(a) }
        throw fail("Expected ',' or ']' after array element")
      }
    case UInt8(ascii: "\""):
      return .string(try string())
    case UInt8(ascii: "t"): return try word("true", .bool(true))
    case UInt8(ascii: "f"): return try word("false", .bool(false))
    case UInt8(ascii: "n"): return try word("null", .null)
    default:
      return try number()
    }
  }

  mutating func word(_ w: String, _ v: JSON) throws -> JSON {
    for c in w.utf8 {
      guard i < b.count, b[i] == c else { throw fail("Unexpected token") }
      i += 1
    }
    return v
  }

  mutating func number() throws -> JSON {
    let start = i
    func digit(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }
    if i < b.count, b[i] == UInt8(ascii: "-") { i += 1 }
    guard i < b.count, digit(b[i]) else { throw fail("Unexpected token") }
    if b[i] == UInt8(ascii: "0") { i += 1 } else { while i < b.count, digit(b[i]) { i += 1 } }
    if i < b.count, b[i] == UInt8(ascii: ".") {
      i += 1
      guard i < b.count, digit(b[i]) else { throw fail("Unterminated fractional number") }
      while i < b.count, digit(b[i]) { i += 1 }
    }
    if i < b.count, b[i] == UInt8(ascii: "e") || b[i] == UInt8(ascii: "E") {
      i += 1
      if i < b.count, b[i] == UInt8(ascii: "+") || b[i] == UInt8(ascii: "-") { i += 1 }
      guard i < b.count, digit(b[i]) else { throw fail("Exponent part is missing a number") }
      while i < b.count, digit(b[i]) { i += 1 }
    }
    let text = String(decoding: b[start..<i], as: UTF8.self)
    return .number(Double(text) ?? .nan)
  }

  mutating func hex4() throws -> UInt32 {
    guard i + 4 <= b.count else { throw fail("Bad Unicode escape") }
    var v: UInt32 = 0
    for _ in 0..<4 {
      let c = b[i]
      let d: UInt32
      switch c {
      case 48...57: d = UInt32(c - 48)
      case 65...70: d = UInt32(c - 55)
      case 97...102: d = UInt32(c - 87)
      default: throw fail("Bad Unicode escape")
      }
      v = v * 16 + d
      i += 1
    }
    return v
  }

  mutating func string() throws -> String {
    i += 1
    var bytes: [UInt8] = []
    var units: [UInt16] = []
    func flushUnits(_ bytes: inout [UInt8], _ units: inout [UInt16]) {
      if units.isEmpty { return }
      bytes.append(contentsOf: Array(String(decoding: units, as: UTF16.self).utf8))
      units.removeAll()
    }
    while true {
      guard i < b.count else { throw fail("Unterminated string") }
      let c = b[i]
      if c == UInt8(ascii: "\"") { i += 1; break }
      if c < 0x20 { throw fail("Bad control character in string literal") }
      if c == UInt8(ascii: "\\") {
        i += 1
        guard i < b.count else { throw fail("Unterminated string") }
        let e = b[i]
        i += 1
        if e == UInt8(ascii: "u") {
          units.append(UInt16(try hex4()))
          continue
        }
        flushUnits(&bytes, &units)
        switch e {
        case UInt8(ascii: "\""): bytes.append(0x22)
        case UInt8(ascii: "\\"): bytes.append(0x5C)
        case UInt8(ascii: "/"): bytes.append(0x2F)
        case UInt8(ascii: "b"): bytes.append(0x08)
        case UInt8(ascii: "f"): bytes.append(0x0C)
        case UInt8(ascii: "n"): bytes.append(0x0A)
        case UInt8(ascii: "r"): bytes.append(0x0D)
        case UInt8(ascii: "t"): bytes.append(0x09)
        default: i -= 1; throw fail("Bad escaped character")
        }
        continue
      }
      flushUnits(&bytes, &units)
      bytes.append(c)
      i += 1
    }
    flushUnits(&bytes, &units)
    return String(decoding: bytes, as: UTF8.self)
  }
}
