import CryptoKit
import Foundation

public enum Hints {
  public static let NAME_MAX = 80
  public static let HINT_MINUTES: Double = 30
  static let HINT_MS = HINT_MINUTES * 60000
  static let REDIRECT = re("^\\d*(?:>>?|<<?|&>>?)$")
  static let ATTACHED = re("^\\d*(?:>|<|&>)")
  static let SCRIPT = re("(?:^|\\/)headroom(?:\\.mjs)?$")
  static let RUN_FLAGS: Set<String> = ["--force", "--quiet", "--keep-tmp", "--no-own-tmp"]
  static let RUN_VALUED: Set<String> = ["--type", "--label", "--priority", "--max-wait", "--session"]

  public static func cleanName(_ text: JSON) -> String? {
    guard case .string(let s) = text else { return nil }
    return Sessions.cutText(s, NAME_MAX)
  }

  static func withoutDir(_ word: String) -> String {
    let all = word.unicodeScalars, line = all.prefix { !["\n", "\r", "\u{2028}", "\u{2029}"].contains($0) }
    return line.lastIndex(of: "/").map { String(all[all.index(after: $0)...]) } ?? word
  }

  public static func keyOf(_ words: [String]) -> String? {
    var w = words.filter { !$0.isEmpty }
    if w.isEmpty { return nil }
    w[0] = withoutDir(w[0])
    let digest = SHA256.hash(data: Data(w.joined(separator: "\u{0}").utf8))
    return String(digest.map { String(format: "%02x", $0) }.joined().prefix(32))
  }

  static func words(_ toks: ArraySlice<Types.Token>) -> [String] {
    var out: [String] = []
    let t = Array(toks)
    var i = 0
    while i < t.count {
      let x = t[i].text
      if REDIRECT.test(x) { i += 1 } else if !ATTACHED.test(x) { out.append(x) }
      i += 1
    }
    return out
  }

  public static func commandKey(_ command: String, _ at: Int) -> String? {
    for toks in Types.segments(command) {
      if let i = toks.firstIndex(where: { $0.at == at }) { return keyOf(words(toks[i...])) }
    }
    return nil
  }

  public static func headroomRunKey(_ command: String) -> String? {
    for toks in Types.segments(command) {
      guard let g = toks.firstIndex(where: { SCRIPT.test($0.text) }), g + 1 < toks.count, toks[g + 1].text == "run" else { continue }
      var i = g + 2
      while i < toks.count {
        let t = toks[i].text
        if t == "--" { i += 1; break }
        if t == "--label" { return nil }
        if RUN_VALUED.contains(t) { i += 1 } else if !RUN_FLAGS.contains(t) { break }
        i += 1
      }
      return keyOf(words(toks[min(i, toks.count)...]))
    }
    return nil
  }

  @discardableResult
  public static func saveHint(_ db: Database, session: JSON, key: JSON, description: JSON, now: Double = nowMs()) throws -> Bool {
    guard let name = cleanName(description), key.truthy, let s = session.asString, !s.isEmpty else { return false }
    let sid = s.jsSlice(0, 64)
    try db.exec("PRAGMA busy_timeout = 200")
    try db.tx {
      try db.prepare("DELETE FROM hints WHERE at < ? OR (session = ? AND key = ?)").run(.number(now - HINT_MS), .string(sid), key)
      try db.prepare("INSERT INTO hints (session, key, description, at) VALUES (?, ?, ?, ?)").run(.string(sid), key, .string(name), .number(now))
    }
    return true
  }

  public static func findHint(_ db: Database, _ key: JSON, session: JSON = .null, mine: JSON = .null, now: Double = nowMs()) throws -> JSON {
    if !key.truthy { return .null }
    let list = try db.prepare("SELECT session, description FROM hints WHERE key = ? AND at >= ? ORDER BY at DESC, id DESC").all(key, .number(now - HINT_MS))
    if session.truthy { return list.first { $0["session"] == session }?["description"] ?? .null }
    if mine.truthy, let own = list.first(where: { $0["session"] == mine }) { return own["description"] }
    return !list.isEmpty && Set(list.map { $0["session"].stringify() }).count == 1 ? list[0]["description"] : .null
  }
}
