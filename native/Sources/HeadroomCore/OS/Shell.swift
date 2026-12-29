import Darwin
import Foundation

public enum Shell {
  static let CLASSES = [
    "acegikmoqsuwy02468BDFHJLNPRTVXZ", "bcfgjknorsvwz034789ADEHILMPQTUXY", "defglmnotuvw12349ABEFGHNOPQVWXY",
    "hijklmnoxyz01234CDEFGHIJTUVWXYZ", "pqrstuvwxyz01234KLMNOPQRSTUVWXYZ", "56789ABCDEFGHIJKLMNOPQRSTUVWXYZ-",
  ]

  static let MEMBER: [UInt8] = CLASSES.enumerated().reduce(into: Array(repeating: 0, count: 256)) { out, c in for b in c.element.utf8 { out[Int(b)] |= 1 << UInt8(c.offset) } }

  public static func print(_ command: String) -> String {
    var kinds = [Int](repeating: 0, count: 1 << CLASSES.count), size = -2
    for b in jsonQuote(command).utf8 {
      kinds[Int(MEMBER[Int(b)])] += 1
      size += 1
    }
    return ([size] + CLASSES.indices.map { c in kinds.indices.reduce(1) { $0 + ($1 >> c & 1) * kinds[$1] } }).map(String.init).joined(separator: ".")
  }

  public static func argv(_ pid: Double) -> [String]? {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, Int32(pid)]
    var size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
    var buf = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 4 else { return nil }
    let count = buf.withUnsafeBytes { Int($0.load(as: Int32.self)) }
    var i = 4
    while i < size, buf[i] != 0 { i += 1 }
    while i < size, buf[i] == 0 { i += 1 }
    var out: [String] = []
    while out.count < count, i < size {
      var j = i
      while j < size, buf[j] != 0 { j += 1 }
      out.append(String(decoding: buf[i..<j], as: UTF8.self))
      i = j + 1
    }
    return out
  }

  static let SESSION = ["CLAUDE_CODE_SESSION_ID=", "CODEX_THREAD_ID="].map { Array($0.utf8) }

  public static func sessions(_ pid: Double) -> [String] {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, Int32(pid)], size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
    var buf = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 4 else { return [] }
    return buf[4..<size].split(separator: 0).compactMap { s in SESSION.first { s.starts(with: $0) }.map { String(decoding: s.dropFirst($0.count), as: UTF8.self) } }
  }

  static let FLAG = dataRe("^-[a-z]*c$")

  public static func command(_ argv: [String]) -> (String?, wrapped: Bool) {
    guard let f = argv.firstIndex(where: { FLAG.test($0) }), f + 1 < argv.count else { return (nil, false) }
    let text = argv[f + 1]
    guard text.hasPrefix("source ") || text.contains("shell-snapshots"), let e = text.range(of: "&& eval ") else { return (text, false) }
    return (word(text[e.upperBound...].utf8), true)
  }

  static func word(_ text: Substring.UTF8View) -> String {
    let b = Array(text)
    var out: [UInt8] = [], i = 0
    let quote = UInt8(ascii: "'"), double = UInt8(ascii: "\""), slash = UInt8(ascii: "\\")
    while i < b.count, b[i] != 32, b[i] != 10 {
      if b[i] == quote {
        i += 1
        while i < b.count, b[i] != quote { out.append(b[i]); i += 1 }
      } else if b[i] == double {
        i += 1
        while i < b.count, b[i] != double {
          if b[i] == slash, i + 1 < b.count, Set("\"\\$`".utf8).contains(b[i + 1]) { i += 1 }
          out.append(b[i])
          i += 1
        }
      } else {
        if b[i] == slash, i + 1 < b.count { i += 1 }
        out.append(b[i])
      }
      i += 1
    }
    return String(decoding: out, as: UTF8.self)
  }
}
