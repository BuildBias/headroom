import Foundation

public struct Event {
  let bytes: [UInt8], spans: [String: Range<Int>], tool: [String: Range<Int>]

  public init?(_ bytes: [UInt8]) {
    let found: (all: [String: Range<Int>], tool: [String: Range<Int>])? = bytes.withUnsafeBufferPointer { b in
      var s = Skip(b: b)
      guard let all = s.object(), s.space(), s.i == b.count else { return nil }
      guard let t = all["tool_input"], b[t.lowerBound] == UInt8(ascii: "{") else { return (all, [:]) }
      s.i = t.lowerBound
      return s.object().map { (all, $0) }
    }
    guard let found else { return nil }
    (self.bytes, spans, tool) = (bytes, found.all, found.tool)
  }

  func value(_ span: Range<Int>?) -> JSON {
    guard let span, ![UInt8(ascii: "{"), UInt8(ascii: "[")].contains(bytes[span.lowerBound]) else { return .null }
    var p = JSONParser(Array(bytes[span]))
    return (try? p.parseDocument()) ?? .null
  }

  public subscript(key: String) -> JSON { value(spans[key]) }

  public func input(_ key: String) -> JSON { value(tool[key]) }

  func written(_ key: String) -> String? {
    guard let span = tool[key], bytes[span.lowerBound] == UInt8(ascii: "\"") else { return nil }
    return String(decoding: bytes[span].dropFirst().dropLast(), as: UTF8.self)
  }

  func id(_ key: String, _ also: String = "_-") -> String? { self[key].asString.flatMap { Tell.isId($0, Tell.AGENT_LEN, also) ? $0 : nil } }

  public var agent: String? { id("agent_id", "_-.:") }

  public var caller: String? { id("agent_id") }

  public var question: JSON {
    var tool = JSON.emptyObject, out = JSON.emptyObject
    for k in ["command", "description", "timeout", "run_in_background"] { tool[k] = input(k) }
    for k in ["session_id", "transcript_path", "cwd"] { out[k] = self[k] }
    out["tool_input"] = tool
    return out
  }
}

struct Skip {
  let b: UnsafeBufferPointer<UInt8>
  var i = 0

  @discardableResult
  mutating func space() -> Bool {
    while i < b.count, b[i] == 0x20 || b[i] == 0x0A || b[i] == 0x0D || b[i] == 0x09 { i += 1 }
    return true
  }

  mutating func take(_ c: Unicode.Scalar) -> Bool {
    space()
    guard i < b.count, b[i] == UInt8(ascii: c) else { return false }
    i += 1
    return true
  }

  mutating func string() -> Bool {
    guard i < b.count, b[i] == UInt8(ascii: "\"") else { return false }
    var from = i + 1
    while from < b.count, let hit = memchr(b.baseAddress! + from, 0x22, b.count - from) {
      let at = UnsafeRawPointer(b.baseAddress!).distance(to: hit)
      var k = at
      while k > from, b[k - 1] == UInt8(ascii: "\\") { k -= 1 }
      from = at + 1
      if (at - k) % 2 == 0 {
        i = from
        return true
      }
    }
    return false
  }

  mutating func value() -> Range<Int>? {
    space()
    let start = i
    var depth = 0
    while i < b.count {
      switch b[i] {
      case UInt8(ascii: "\""): if !string() { return nil }
      case UInt8(ascii: "{"), UInt8(ascii: "["):
        depth += 1
        i += 1
        continue
      case UInt8(ascii: "}"), UInt8(ascii: "]"):
        if depth == 0 { return nil }
        depth -= 1
        i += 1
      default:
        if depth > 0 {
          i += 1
          continue
        }
        while i < b.count, ![0x20, 0x0A, 0x0D, 0x09, UInt8(ascii: ","), UInt8(ascii: "}")].contains(b[i]) { i += 1 }
        return i > start ? start..<i : nil
      }
      if depth == 0 { return start..<i }
    }
    return nil
  }

  mutating func object() -> [String: Range<Int>]? {
    var out: [String: Range<Int>] = [:]
    guard take("{") else { return nil }
    if take("}") { return out }
    repeat {
      space()
      let from = i
      guard string() else { return nil }
      var key = String(decoding: b[from + 1..<i - 1], as: UTF8.self)
      if key.contains("\\") {
        var p = JSONParser(Array(b[from..<i]))
        guard let k = try? p.string() else { return nil }
        key = k
      }
      guard take(":"), let v = value() else { return nil }
      out[key] = v
    } while take(",")
    return take("}") ? out : nil
  }
}
