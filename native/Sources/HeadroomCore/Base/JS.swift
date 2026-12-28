import Foundation

public func jsNumber(_ d: Double) -> String {
  if d.isNaN { return "NaN" }
  if d.isInfinite { return d < 0 ? "-Infinity" : "Infinity" }
  if d == 0 { return "0" }
  if d < 0 { return "-" + jsNumber(-d) }
  let (digits, n) = shortestDigits(d)
  let k = digits.count
  if k <= n && n <= 21 { return digits + String(repeating: "0", count: n - k) }
  if 0 < n && n <= 21 {
    let cut = digits.index(digits.startIndex, offsetBy: n)
    return String(digits[..<cut]) + "." + String(digits[cut...])
  }
  if -6 < n && n <= 0 { return "0." + String(repeating: "0", count: -n) + digits }
  let e = n - 1
  let sign = e < 0 ? "-" : "+"
  let head = String(digits.prefix(1)), rest = String(digits.dropFirst())
  return head + (rest.isEmpty ? "" : "." + rest) + "e" + sign + String(abs(e))
}

func shortestDigits(_ d: Double) -> (String, Int) {
  let text = "\(d)"
  var mant = Substring(text), exp = 0
  if let e = text.firstIndex(where: { $0 == "e" || $0 == "E" }) {
    mant = text[..<e]
    exp = Int(text[text.index(after: e)...]) ?? 0
  }
  var intPart = mant, frac = Substring("")
  if let dot = mant.firstIndex(of: ".") {
    intPart = mant[..<dot]
    frac = mant[mant.index(after: dot)...]
  }
  var all = Array(intPart + frac)
  var point = intPart.count + exp
  while all.first == "0" { all.removeFirst(); point -= 1 }
  while all.last == "0" { all.removeLast() }
  return (String(all), point)
}

public func jsRound(_ x: Double) -> Double {
  if !x.isFinite { return x }
  let f = x.rounded(.down)
  return x - f >= 0.5 ? f + 1 : f
}

public func roundTo(_ v: Double, _ d: Int = 1) -> Double {
  let p = pow(10.0, Double(d))
  return jsRound(v * p) / p
}

public func toFixed(_ x: Double, _ f: Int) -> String {
  if x.isNaN { return "NaN" }
  if abs(x) >= 1e21 || x.isInfinite { return jsNumber(x) }
  let neg = x < 0
  let long = String(format: "%.\(f + 60)f", abs(x))
  var chars = Array(long)
  let dot = chars.firstIndex(of: ".")!
  let keep = f == 0 ? dot : dot + 1 + f
  let up = chars[keep == dot ? dot + 1 : keep] >= "5"
  chars = Array(chars[..<keep])
  if up {
    var j = chars.count - 1
    while j >= 0 {
      if chars[j] == "." { j -= 1; continue }
      if chars[j] == "9" { chars[j] = "0"; j -= 1; continue }
      chars[j] = Character(String(chars[j].wholeNumberValue! + 1))
      break
    }
    if j < 0 { chars.insert("1", at: 0) }
  }
  return (neg ? "-" : "") + String(chars)
}

public extension Double {
  var js: String { jsNumber(self) }
}

public extension Int {
  var js: String { String(self) }
}

public extension String {
  var jsLength: Int { utf16.count }

  func jsSlice(_ start: Int, _ end: Int? = nil) -> String {
    let u = Array(utf16)
    let n = u.count
    func clamp(_ v: Int) -> Int { v < 0 ? max(0, n + v) : min(v, n) }
    let a = clamp(start), b = clamp(end ?? n)
    if a >= b { return "" }
    return String(decoding: u[a..<b], as: UTF16.self)
  }

  func padEnd(_ length: Int, _ pad: String = " ") -> String {
    let n = utf16.count
    if n >= length || pad.isEmpty { return self }
    return self + jsRepeat(pad, length - n)
  }

  func padStart(_ length: Int, _ pad: String = " ") -> String {
    let n = utf16.count
    if n >= length || pad.isEmpty { return self }
    return jsRepeat(pad, length - n) + self
  }

  var jsTrim: String { trimmingCharacters(in: jsSpaces) }

  func jsSplit(_ sep: String) -> [String] {
    if sep.isEmpty { return map { String($0) } }
    return components(separatedBy: sep)
  }
}

let jsSpaces: CharacterSet = {
  var s = CharacterSet(charactersIn: "\t\n\u{0B}\u{0C}\r \u{A0}\u{1680}\u{2028}\u{2029}\u{202F}\u{205F}\u{3000}\u{FEFF}")
  s.insert(charactersIn: "\u{2000}"..."\u{200A}")
  return s
}()

public func isJSSpace(_ u: UInt16) -> Bool {
  switch u {
  case 0x09...0x0D, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: return true
  default: return false
  }
}

func jsRepeat(_ pad: String, _ count: Int) -> String {
  let p = Array(pad.utf16)
  var out: [UInt16] = []
  while out.count < count { out.append(p[out.count % p.count]) }
  return String(decoding: out, as: UTF16.self)
}

public func stableSorted<T>(_ a: [T], by before: (T, T) -> Bool) -> [T] {
  a.enumerated().sorted { before($0.element, $1.element) || (!before($1.element, $0.element) && $0.offset < $1.offset) }.map(\.element)
}

public func jsSort<T>(_ a: [T], _ compare: (T, T) -> Double) -> [T] {
  a.enumerated().sorted {
    let c = compare($0.element, $1.element)
    return c < 0 || (!(c > 0) && $0.offset < $1.offset)
  }.map(\.element)
}

public func localeCompare(_ a: String, _ b: String) -> Double {
  switch a.compare(b, options: [], range: nil, locale: Locale(identifier: "en_US")) {
  case .orderedAscending: return -1
  case .orderedDescending: return 1
  case .orderedSame: return 0
  }
}

public final class JSRegExp: @unchecked Sendable {
  public let source: String
  public let flags: String
  private enum Engine { case own(Pattern), system(NSRegularExpression) }
  private let engine: Engine
  public var global: Bool { flags.contains("g") }
  var isOwn: Bool { if case .own = engine { true } else { false } }

  public init(_ source: String, _ flags: String = "", quick: Bool = false) throws {
    self.source = source
    self.flags = flags
    if quick, flags.isEmpty || flags == "g", let own = Pattern.read(source) {
      engine = .own(own)
      return
    }
    var opts: NSRegularExpression.Options = []
    if flags.contains("i") { opts.insert(.caseInsensitive) }
    if flags.contains("m") { opts.insert(.anchorsMatchLines) }
    if flags.contains("s") { opts.insert(.dotMatchesLineSeparators) }
    do {
      engine = .system(try NSRegularExpression(pattern: JSRegExp.translate(source, multiline: flags.contains("m")), options: opts))
    } catch {
      throw JSONError(message: "Invalid regular expression: /\(source)/\(flags): \(error.localizedDescription)")
    }
  }

  static func translate(_ s: String, multiline: Bool) -> String {
    var out = "", inClass = false, escaped = false
    for c in s {
      if escaped { out.append(c); escaped = false; continue }
      if c == "\\" { out.append(c); escaped = true; continue }
      if inClass {
        if c == "]" { inClass = false }
        if c == "[" { out += "\\["; continue }
        out.append(c)
        continue
      }
      if c == "[" { inClass = true; out.append(c); continue }
      if c == "$" && !multiline { out += "(?!(?s:.))"; continue }
      out.append(c)
    }
    return out
  }

  public func test(_ s: String) -> Bool {
    switch engine {
    case .own(let pattern):
      var s = s
      return s.withUTF8 { pattern.matches($0) }
    case .system(let re): return re.firstMatch(in: s, range: NSRange(location: 0, length: s.utf16.count)) != nil
    }
  }

  private func find(_ s: String, all: Bool) -> [[NSRange]] {
    switch engine {
    case .own(let pattern):
      var s = s
      return s.withUTF8 { text in
        let found = all ? pattern.all(in: text) : pattern.first(in: text).map { [$0] } ?? []
        if found.isEmpty { return [] }
        var at = 0, units = 0
        func place(_ byte: Int) -> Int {
          if byte < at { (at, units) = (0, 0) }
          while at < byte {
            units += text[at] >= 0xF0 ? 2 : text[at] & 0xC0 == 0x80 ? 0 : 1
            at += 1
          }
          return units
        }
        func range(_ r: Range<Int>?) -> NSRange {
          guard let r else { return NSRange(location: NSNotFound, length: 0) }
          let from = place(r.lowerBound)
          return NSRange(location: from, length: place(r.upperBound) - from)
        }
        return found.map { m in [range(m.range)] + (0..<pattern.groups).map { range(m[$0 + 1]) } }
      }
    case .system(let re):
      let whole = NSRange(location: 0, length: s.utf16.count)
      let found = all ? re.matches(in: s, range: whole) : re.firstMatch(in: s, range: whole).map { [$0] } ?? []
      return found.map { m in (0..<m.numberOfRanges).map { m.range(at: $0) } }
    }
  }

  public func exec(_ s: String) -> JSMatch? { find(s, all: false).first.map { JSMatch($0, s as NSString) } }

  public func matchAll(_ s: String) -> [JSMatch] {
    let ns = s as NSString
    return find(s, all: true).map { JSMatch($0, ns) }
  }

  public func replace(_ s: String, _ with: (JSMatch) -> String) -> String {
    let list = find(s, all: global)
    if list.isEmpty { return s }
    let ns = s as NSString
    var out = "", at = 0
    for m in list {
      out += ns.substring(with: NSRange(location: at, length: m[0].location - at))
      out += with(JSMatch(m, ns))
      at = m[0].location + m[0].length
    }
    return out + ns.substring(from: at)
  }

  public func replace(_ s: String, _ template: String) -> String {
    replace(s) { m in
      var out = "", chars = Array(template), i = 0
      while i < chars.count {
        let c = chars[i]
        if c == "$", i + 1 < chars.count {
          let n = chars[i + 1]
          if n == "$" { out.append("$"); i += 2; continue }
          if n == "&" { out += m[0] ?? ""; i += 2; continue }
          if let d = n.wholeNumberValue, d > 0, d < m.groups.count { out += m[d] ?? ""; i += 2; continue }
        }
        out.append(c)
        i += 1
      }
      return out
    }
  }

  public func split(_ s: String) -> [String] {
    let ns = s as NSString
    var out: [String] = [], at = 0
    for r in find(s, all: true).map({ $0[0] }) where r.length > 0 || r.location < ns.length {
      if r.length == 0 && r.location == at && at == 0 { continue }
      out.append(ns.substring(with: NSRange(location: at, length: r.location - at)))
      at = r.location + r.length
    }
    out.append(ns.substring(from: at))
    return out
  }
}

public struct JSMatch {
  public let groups: [String?]
  public let index: Int
  init(_ ranges: [NSRange], _ ns: NSString) {
    groups = ranges.map { $0.location == NSNotFound ? nil : ns.substring(with: $0) }
    index = ranges[0].location
  }
  public subscript(_ i: Int) -> String? { i < groups.count ? groups[i] : nil }
}

nonisolated(unsafe) var regexCache: [String: JSRegExp] = [:]
let regexLock = NSLock()

public func re(_ source: String, _ flags: String = "") -> JSRegExp {
  let key = flags + "/" + source
  regexLock.lock()
  defer { regexLock.unlock() }
  if let r = regexCache[key] { return r }
  let r = try! JSRegExp(source, flags, quick: true)
  regexCache[key] = r
  return r
}

public func nowMs() -> Double { (Date().timeIntervalSince1970 * 1000).rounded(.down) }

public func isoString(_ ms: Double) -> String {
  var t = time_t((ms / 1000).rounded(.down))
  let milli = Int(ms - Double(t) * 1000)
  var tm = tm()
  gmtime_r(&t, &tm)
  func p(_ v: Int32, _ w: Int) -> String { String(v).padStart(w, "0") }
  return "\(p(tm.tm_year + 1900, 4))-\(p(tm.tm_mon + 1, 2))-\(p(tm.tm_mday, 2))T\(p(tm.tm_hour, 2)):\(p(tm.tm_min, 2)):\(p(tm.tm_sec, 2)).\(String(milli).padStart(3, "0"))Z"
}

public func parseISO(_ s: String) -> Double? {
  let text = Array(s.utf8)
  if text.count == 24, zip(text, "dddd-dd-ddTdd:dd:dd.dddZ".utf8).allSatisfy({ $1 == UInt8(ascii: "d") ? $0 &- 48 < 10 : $0 == $1 }) {
    func number(_ r: Range<Int>) -> Int32 { text[r].reduce(0) { $0 * 10 + Int32($1 - 48) } }
    var tm = tm()
    (tm.tm_year, tm.tm_mon, tm.tm_mday) = (number(0..<4) - 1900, number(5..<7) - 1, number(8..<10))
    (tm.tm_hour, tm.tm_min, tm.tm_sec) = (number(11..<13), number(14..<16), number(17..<19))
    let given = tm, t = timegm(&tm)
    if t >= 0, given.tm_mon == tm.tm_mon, given.tm_mday == tm.tm_mday, given.tm_hour == tm.tm_hour, given.tm_min == tm.tm_min, given.tm_sec == tm.tm_sec {
      return Double(t * 1000 + Int(number(20..<23)))
    }
  }
  let f = ISO8601DateFormatter()
  f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
  if let d = f.date(from: s) { return (d.timeIntervalSince1970 * 1000).rounded() }
  f.formatOptions = [.withInternetDateTime]
  return f.date(from: s).map { ($0.timeIntervalSince1970 * 1000).rounded() }
}

public struct LocalTime {
  public var year, month, day, hours, minutes, seconds: Int
}

public func localTime(_ ms: Double) -> LocalTime {
  var t = time_t((ms / 1000).rounded(.down))
  var tm = tm()
  localtime_r(&t, &tm)
  return LocalTime(year: Int(tm.tm_year) + 1900, month: Int(tm.tm_mon) + 1, day: Int(tm.tm_mday), hours: Int(tm.tm_hour), minutes: Int(tm.tm_min), seconds: Int(tm.tm_sec))
}

public func startOfLocalDay(_ ms: Double) -> Double {
  var t = time_t((ms / 1000).rounded(.down))
  var tm = tm()
  localtime_r(&t, &tm)
  tm.tm_hour = 0
  tm.tm_min = 0
  tm.tm_sec = 0
  tm.tm_isdst = -1
  return Double(mktime(&tm)) * 1000
}

public enum Env {
  public static let current = ProcessInfo.processInfo.environment
  public static func get(_ name: String, _ env: [String: String] = Env.current) -> String? {
    guard let v = env[name], !v.isEmpty else { return nil }
    return v
  }
}

public func basename(_ p: String) -> String {
  var s = Substring(p)
  while s.count > 1 && s.hasSuffix("/") { s = s.dropLast() }
  if s == "/" { return "" }
  if let i = s.lastIndex(of: "/") { return String(s[s.index(after: i)...]) }
  return String(s)
}

public func joinPath(_ parts: String...) -> String {
  let joined = parts.filter { !$0.isEmpty }.joined(separator: "/")
  if joined.isEmpty { return "." }
  let absolute = joined.hasPrefix("/")
  var out: [Substring] = []
  for seg in joined.split(separator: "/", omittingEmptySubsequences: true) {
    if seg == "." { continue }
    if seg == ".." {
      if let last = out.last, last != ".." { out.removeLast() } else if !absolute { out.append(seg) }
      continue
    }
    out.append(seg)
  }
  let body = out.joined(separator: "/")
  return absolute ? "/" + body : (body.isEmpty ? "." : body)
}

public func fileExists(_ p: String) -> Bool { FileManager.default.fileExists(atPath: p) }

public func readText(_ p: String) -> String? {
  guard let d = FileManager.default.contents(atPath: p) else { return nil }
  return String(decoding: d, as: UTF8.self)
}

public func mkdirp(_ p: String) throws {
  try FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
}

public func writeText(_ p: String, _ text: String) throws {
  guard FileManager.default.createFile(atPath: p, contents: Data(text.utf8)) else {
    throw JSONError(message: "cannot write \(p)")
  }
}

public func writeAtomic(_ p: String, _ text: String) throws {
  let tmp = "\(p).\(getpid())"
  try writeText(tmp, text)
  guard rename(tmp, p) == 0 else { throw JSONError(message: "cannot rename \(tmp)") }
}

public func stderrWrite(_ s: String) {
  var rest = Array(s.utf8)[...]
  while !rest.isEmpty {
    let n = rest.withUnsafeBytes { write(2, $0.baseAddress, $0.count) }
    if n < 0 && errno != EINTR { return }
    rest = rest.dropFirst(max(0, n))
  }
}
