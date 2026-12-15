import Foundation

public struct JobType {
  public var name: String
  public var heavy: Bool
  public var memMB: Double
  public var cpu: Double
  public var minutes: Double
  public var diskMB: Double
  public var match: [JSRegExp]
}

public struct TypeSet {
  public var list: [JobType]
  public var other: JobType
  public func named(_ name: String) -> JobType? { name == "other" ? other : list.first { $0.name == name } }
}

public struct Located {
  public var type: JobType
  public var at: Int
  public var text: String
}

public enum Types {
  static let E = "(?=\\s|$)"
  static let NODE = "node(?: -\\S+)*"

  public static let SEED: [(String, JSON)] = [
    ("test-file", ["heavy": false, "memMB": 400, "cpu": 1, "minutes": 1, "diskMB": 100,
                   "match": [.string("^\(NODE) --test(?: -\\S+)* [^\\s*?\\[-][^\\s*?\\[]*\\.[cm]?[jt]sx?$")]]),
    ("test-suite", ["heavy": true, "memMB": 1500, "cpu": 4, "minutes": 10, "diskMB": 400,
                    "match": [.string("^npm (?:run |run-script )?test\(E)"), .string("^npm t\(E)"), .string("^\(NODE) --test\(E)")]]),
    ("rust-build", ["heavy": true, "memMB": 2500, "cpu": 6, "minutes": 8, "diskMB": 3000,
                    "match": [.string("^cargo(?: [+-]\\S+)* (?:build|check|test|clippy|run|b|c|t|r)\(E)"), .string("^(?:npx |pnpm |yarn |cargo |npm exec )?tauri (?:build|dev)\(E)"),
                              .string("^npm run tauri (?:-- )?(?:build|dev)\(E)")]]),
    ("browser-sweep", ["heavy": true, "memMB": 1500, "cpu": 4, "minutes": 10, "diskMB": 200,
                       "match": [.string("^(?:npx |pnpm exec |yarn )?playwright\(E)")]]),
    ("bench", ["heavy": true, "memMB": 2500, "cpu": 4, "minutes": 15, "diskMB": 5000,
               "match": [.string("^npm run bench(?::\\S+)?\(E)"), .string("^colima start\(E)"), .string("^docker run\(E)"), .string("^docker(?: |-)compose(?: \\S+)* up\(E)")]]),
    ("xcode", ["heavy": true, "memMB": 3000, "cpu": 6, "minutes": 10, "diskMB": 3000,
               "match": [.string("^xcodebuild\(E)"), .string("^swift (?:build|test)\(E)")]]),
    ("install", ["heavy": false, "memMB": 600, "cpu": 2, "minutes": 2, "diskMB": 500,
                 "match": [.string("^npm (?:ci|install|i)\(E)"), .string("^pnpm (?:install|i)\(E)"), "^yarn(?: install)?(?: --\\S+)*$"]]),
  ]

  public static let OTHER: JSON = ["name": "other", "heavy": false, "memMB": 500, "cpu": 2, "minutes": 2, "diskMB": 100, "match": []]

  static func spread(_ parts: JSON...) -> JSON {
    var o = JSONObject()
    for p in parts { for (k, v) in p.asObject ?? JSONObject() { o[k] = v } }
    return .object(o)
  }

  static func make(_ name: String, _ t: JSON) throws -> JobType {
    let num = { (k: String) in t[k].asDouble ?? .nan }
    return JobType(name: name, heavy: t["heavy"].truthy, memMB: num("memMB"), cpu: num("cpu"), minutes: num("minutes"), diskMB: num("diskMB"),
                   match: try (t["match"].asArray ?? []).map { try JSRegExp($0.jsText) })
  }

  public static func buildTypes(_ over: JSON = .emptyObject) throws -> TypeSet {
    let seedNames = Set(SEED.map(\.0))
    let added = try over.entries.filter { !seedNames.contains($0.key) && $0.key != "other" }
      .map { try make($0.key, spread(OTHER, ["match": []], $0.value)) }
    let seeded = try SEED.map { try make($0.0, spread($0.1, over[$0.0])) }
    return TypeSet(list: added + seeded, other: try make("other", spread(OTHER, over["other"])))
  }

  nonisolated(unsafe) public static let defaultTypes: TypeSet = try! buildTypes()

  static func u(_ c: Unicode.Scalar) -> UInt16 { UInt16(c.value) }

  public struct Token { public var text: String; public var at: Int }

  public static func segments(_ cmd: String) -> [[Token]] {
    let c = Array(cmd.utf16)
    var segs: [[Token]] = []
    var toks: [(units: [UInt16], at: Int)] = []
    var cur: (units: [UInt16], at: Int)? = nil
    var quote: UInt16? = nil
    func end() { if let x = cur { toks.append(x) }; cur = nil }
    func cut() {
      end()
      if !toks.isEmpty { segs.append(toks.map { Token(text: String(decoding: $0.units, as: UTF16.self), at: $0.at) }) }
      toks = []
    }
    func add(_ ch: UInt16, _ i: Int) {
      if cur == nil { cur = ([], i) }
      cur!.units.append(ch)
    }
    let bs = u("\\"), sq = u("'"), dq = u("\""), nl = u("\n"), amp = u("&")
    let cutters: Set<UInt16> = [u(";"), u("|"), u("("), u(")")]
    var i = 0
    while i < c.count {
      let ch = c[i]
      if let q = quote {
        if ch == q { quote = nil }
        else if ch == bs && q == dq && i + 1 < c.count { i += 1; cur!.units.append(c[i]) }
        else { cur!.units.append(ch) }
      } else if ch == bs {
        if i + 1 < c.count && c[i + 1] == nl { i += 1 }
        else if i + 1 < c.count { i += 1; add(c[i], i - 1) }
      } else if ch == sq || ch == dq {
        if cur == nil { cur = ([], i) }
        quote = ch
      } else if ch == nl { cut() }
      else if isJSSpace(ch) { end() }
      else if cutters.contains(ch) || (ch == amp && !(cur?.units.last.map { $0 == u("<") || $0 == u(">") } ?? false)) {
        cut()
        if i + 1 < c.count && c[i + 1] == ch { i += 1 }
      } else { add(ch, i) }
      i += 1
    }
    cut()
    return segs
  }

  static let WRAPPERS: Set<String> = ["time", "nohup", "command", "exec", "caffeinate"]
  static let assign = re("^[A-Za-z_]\\w*=")

  static func verb(_ toks: [Token]) -> Int { skip(toks.map(\.text)) }

  static func skip(_ words: [String]) -> Int {
    var i = 0
    func flags() { while i < words.count && words[i].hasPrefix("-") { i += 1 } }
    while i < words.count {
      let t = words[i]
      if assign.test(t) { i += 1 }
      else if t == "env" || WRAPPERS.contains(t) { i += 1; flags() }
      else if t == "nice" { i += 1; if i < words.count && words[i] == "-n" { i += 2 } else { flags() } }
      else if t == "timeout" || t == "gtimeout" { i += 1; flags(); i += 1 }
      else { break }
    }
    return i
  }

  static let redirectAlone = re("^\\d*(?:>>?|<<?|&>>?)$")
  static let redirectGlued = re("^\\d*(?:>|<|&>)")
  static let dirPrefix = re("^.*\\/")

  static func words(_ toks: [Token], _ from: Int) -> [String] {
    var out: [String] = []
    var i = from
    while i < toks.count {
      let t = toks[i].text
      if redirectAlone.test(t) { i += 1 }
      else if !redirectGlued.test(t) { out.append(out.isEmpty ? dirPrefix.replace(t, "") : t) }
      i += 1
    }
    return out
  }

  static func normal(_ toks: [Token], _ from: Int) -> String { words(toks, from).joined(separator: " ") }

  static let SETUP: Set<String> = ["cd", "pushd", "popd", "export", "set", "unset", "source", ".", "ulimit", "umask", "true", ":"]
  static let RUNNERS: Set<String> = ["npm", "pnpm", "yarn", "bun"]
  static let SCRIPTS: Set<String> = ["run", "run-script", "exec"]

  static func inner(_ w: [String]) -> [String]? {
    var w = Array(w[skip(w)...])
    if w.count > 1 && w[0] == "node" && dirPrefix.replace(w[1], "") == "headroom.mjs" { w[1] = "headroom"; w.removeFirst() }
    guard w.count > 1, dirPrefix.replace(w[0], "") == "headroom", w[1] == "run", let dd = w.firstIndex(of: "--") else { return nil }
    return Array(w[(dd + 1)...])
  }

  public static func shape(_ cmd: String?) -> String? {
    guard let cmd else { return nil }
    for toks in segments(cmd) {
      if let rest = inner(words(toks, 0)) { return shape(rest.joined(separator: " ")) }
      let cut = words(toks, 0).joined(separator: " ").jsSlice(0, Store.CMD_LEN).split(separator: " ").map(String.init)
      let w = Array(cut[skip(cut)...])
      guard let first = w.first.map({ dirPrefix.replace($0, "") }), !first.isEmpty, !SETUP.contains(first) else { continue }
      let args = w.dropFirst().filter { !$0.hasPrefix("-") || ($0.hasPrefix("--") && $0.count > 2 && !$0.contains("=")) }
      guard let a = args.first else { return first }
      return RUNNERS.contains(first) && SCRIPTS.contains(a) && args.count > 1 ? "\(first) \(a) \(args[1])" : "\(first) \(a)"
    }
    return nil
  }

  static let ASKING = re("\\s(?:--help|-h|--version|-version|-V|--dry|--dry-run|-showBuildSettings|-list)(?:\\s|$)")

  public static func locate(_ cmd: String?, _ types: TypeSet = defaultTypes) -> Located? {
    guard let cmd, !cmd.jsTrim.isEmpty else { return nil }
    let segs = segments(cmd).map { toks -> (text: String, at: Int?) in
      let at = toks.first { !assign.test($0.text) }?.at
      return (normal(toks, verb(toks)), at)
    }
    for t in types.list {
      for s in segs {
        if let at = s.at, !ASKING.test(s.text), t.match.contains(where: { $0.test(s.text) }) { return Located(type: t, at: at, text: s.text) }
      }
    }
    return nil
  }

  public static func describe(_ t: JobType) -> JSON {
    ["type": .string(t.name), "heavy": .bool(t.heavy), "guess": ["memMB": .number(t.memMB), "cpu": .number(t.cpu), "minutes": .number(t.minutes), "diskMB": .number(t.diskMB)]]
  }

  public static func classify(_ cmd: String?, _ types: TypeSet = defaultTypes) -> JSON? {
    locate(cmd, types).map { describe($0.type) }
  }
}
