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
  public var nested = false
  public var hits = 1
}

public enum Types {
  static let E = "(?=\\s|$)"
  static let NODE = "node(?: -\\S+)*"
  static let PM = "(?:npm|pnpm|yarn|bun)"
  static let SCRIPT = "(?:run |run-script )?"

  public static let SEED: [(String, JSON)] = [
    ("test-file", ["heavy": false, "memMB": 400, "cpu": 1, "minutes": 1, "diskMB": 100,
                   "match": [.string("^\(NODE) --test(?: -\\S+)* [^\\s*?\\[-][^\\s*?\\[]*\\.[cm]?[jt]sx?$")]]),
    ("test-suite", ["heavy": true, "memMB": 1500, "cpu": 4, "minutes": 10, "diskMB": 400,
                    "match": [.string("^\(PM) \(SCRIPT)test\\S*\(E)"), .string("^npm t\(E)"), .string("^\(NODE) --test\(E)"), .string("^(?:vitest|jest|mocha|pytest)\(E)"),
                              .string("^python3? -m pytest\(E)"), .string("^(?:go|deno) test\(E)")]]),
    ("rust-build", ["heavy": true, "memMB": 2500, "cpu": 6, "minutes": 8, "diskMB": 3000,
                    "match": [.string("^cargo(?: [+-]\\S+)* (?:build|check|test|clippy|run|b|c|t|r)\(E)"), .string("^(?:npx |pnpm |yarn |cargo |npm exec )?tauri (?:build|dev)\(E)"),
                              .string("^\(PM) \(SCRIPT)tauri (?:-- )?(?:build|dev)\(E)")]]),
    ("js-build", ["heavy": true, "memMB": 1500, "cpu": 4, "minutes": 10, "diskMB": 400,
                  "match": [.string("^\(PM) \(SCRIPT)build\\S*\(E)"), .string("^(?:vite|next) build\(E)")]]),
    ("jvm-build", ["heavy": true, "memMB": 2500, "cpu": 6, "minutes": 8, "diskMB": 3000,
                   "match": [.string("^(?:gradlew?|mvnw?)\(E)")]]),
    ("image-build", ["heavy": true, "memMB": 2500, "cpu": 6, "minutes": 8, "diskMB": 3000,
                     "match": [.string("^docker (?:buildx )?build\(E)")]]),
    ("browser-sweep", ["heavy": true, "memMB": 1500, "cpu": 4, "minutes": 10, "diskMB": 200,
                       "match": [.string("^(?:pnpm |yarn )?playwright test\(E)"), .string("^cypress run\(E)")]]),
    ("bench", ["heavy": true, "memMB": 2500, "cpu": 4, "minutes": 15, "diskMB": 5000,
               "match": [.string("^\(PM) \(SCRIPT)bench\\S*\(E)")]]),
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
                   match: try (t["match"].asArray ?? []).map { try JSRegExp($0.jsText, quick: true) })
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

  public struct Simple { public var toks: [Token]; public var parent: Int?; public var sep: String; public var next: Int }

  static let PLAIN: [Bool] = (0..<128).map { "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-./:=_@+,%".utf8.contains($0) }

  nonisolated(unsafe) static var parsed: [String: [Simple]] = [:]
  static let parsedLock = NSLock()

  public static func parse(_ cmd: String) -> [Simple] {
    parsedLock.lock()
    defer { parsedLock.unlock() }
    if let known = parsed[cmd] { return known }
    if parsed.count == 64 { parsed.removeAll() }
    let read = read(cmd)
    parsed[cmd] = read
    return read
  }

  static func read(_ cmd: String) -> [Simple] {
    let c = Array(cmd.utf16), n = c.count
    let bs = u("\\"), sq = u("'"), dq = u("\""), nl = u("\n"), amp = u("&"), lt = u("<"), gt = u(">"), lp = u("("), rp = u(")")
    let dollar = u("$"), tick = u("`"), lb = u("{"), rb = u("}"), hash = u("#"), pipe = u("|"), tab = u("\t"), dash = u("-")
    let ops: Set<UInt16> = [u(";"), amp, pipe, lp, rp]
    let stops: Set<UInt16> = [u(";"), amp, pipe, lp, rp, lt, gt]
    let escaped: Set<UInt16> = [dollar, tick, dq, bs]
    var out: [Simple?] = []
    var pending: [(word: String, dash: Bool)] = []
    func at(_ i: Int) -> UInt16? { i < n ? c[i] : nil }
    func plain(_ i: Int) -> Int {
      var j = i
      while j < n, c[j] < 0x80, PLAIN[Int(c[j])] { j += 1 }
      return j
    }
    func str(_ a: Int, _ b: Int) -> String { a < min(b, n) ? String(decoding: c[a..<min(b, n)], as: UTF16.self) : "" }
    func close(_ from: Int, _ open: UInt16, _ shut: UInt16) -> Int {
      var d = 0, j = from
      while j < n {
        if c[j] == open { d += 1 } else if c[j] == shut { d -= 1; if d == 0 { break } }
        j += 1
      }
      return j
    }
    func body(_ from: Int) -> Int {
      var i = from
      for d in pending {
        while i < n {
          var j = i
          while j < n && c[j] != nl { j += 1 }
          var k = i
          if d.dash { while k < j && c[k] == tab { k += 1 } }
          let line = str(k, j)
          i = j + 1
          if line == d.word { break }
        }
      }
      pending = []
      return min(i, n)
    }
    func lex(_ from: Int, _ parent: Int?, _ shut: UInt16?) -> Int {
      var i = from
      var toks: [Token] = [], cur: Token? = nil
      out.append(nil)
      var slot = out.count - 1
      func end() { if let t = cur { toks.append(t) }; cur = nil }
      func cut(_ sep: String, _ next: Int) {
        end()
        if !toks.isEmpty { out[slot] = Simple(toks: toks, parent: parent, sep: sep, next: next) }
        toks = []
        out.append(nil)
        slot = out.count - 1
      }
      func add(_ s: String, _ p: Int) {
        if cur == nil { cur = Token(text: "", at: p) }
        cur!.text += s
      }
      func sub(_ j: Int, _ to: UInt16) -> Int { lex(j, slot, to) }
      while i < n {
        let word = plain(i)
        if word > i { add(str(i, word), i); i = word; continue }
        let ch = c[i], nx = at(i + 1)
        if ch == shut { cut(String(decoding: [ch], as: UTF16.self), i + 1); return i + 1 }
        if ch == bs {
          if let x = nx, x != nl { add(String(decoding: [x], as: UTF16.self), i) }
          i += 2
        } else if ch == sq {
          var j = i + 1
          while j < n && c[j] != sq { j += 1 }
          add(str(i + 1, j), i)
          i = j + 1
        } else if ch == dq {
          add("", i)
          i += 1
          while i < n && c[i] != dq {
            let x = c[i]
            if x == bs && i + 1 < n {
              let e = c[i + 1]
              if e != nl { cur!.text += escaped.contains(e) ? str(i + 1, i + 2) : str(i, i + 2) }
              i += 2
            } else if x == dollar && at(i + 1) == lp && at(i + 2) != lp {
              let j = sub(i + 2, rp)
              cur!.text += str(i, j)
              i = j
            } else if x == tick {
              let j = sub(i + 1, tick)
              cur!.text += str(i, j)
              i = j
            } else { let j = max(i + 1, plain(i)); cur!.text += str(i, j); i = j }
          }
          i += 1
        } else if ch == dollar && nx == lp && at(i + 2) == lp {
          let j = close(i + 1, lp, rp)
          add(str(i, j + 1), i)
          i = j + 1
        } else if (ch == dollar || ch == lt || ch == gt) && nx == lp {
          let j = sub(i + 2, rp)
          add(str(i, j), i)
          i = j
        } else if ch == dollar && nx == lb {
          let j = close(i + 1, lb, rb)
          add(str(i, j + 1), i)
          i = j + 1
        } else if ch == tick {
          let j = sub(i + 1, tick)
          add(str(i, j), i)
          i = j
        } else if ch == hash && cur == nil {
          while i < n && c[i] != nl { i += 1 }
        } else if ch == nl {
          cut("\n", i + 1)
          i = body(i + 1)
        } else if ch == lt && nx == lt && at(i + 2) != lt {
          end()
          var j = i + 2, word = ""
          let dashed = at(j) == dash
          if dashed { j += 1 }
          while j < n && (c[j] == u(" ") || c[j] == tab) { j += 1 }
          while j < n && !isJSSpace(c[j]) && !stops.contains(c[j]) {
            let x = c[j]
            if x == sq || x == dq {
              var k = j + 1
              while k < n && c[k] != x { k += 1 }
              word += str(j + 1, k)
              j = k + 1
            } else if x == bs { word += str(j + 1, j + 2); j += 2 }
            else { word += str(j, j + 1); j += 1 }
          }
          if !word.isEmpty { pending.append((word, dashed)) }
          i = j
        } else if isJSSpace(ch) { end(); i += 1 }
        else if ch == amp && (nx == gt || (cur?.text.utf16.last.map { $0 == lt || $0 == gt } ?? false)) { add("&", i); i += 1 }
        else if ops.contains(ch) {
          let two = nx == ch || (ch == pipe && nx == amp)
          cut(str(i, i + (two ? 2 : 1)), i + (two ? 2 : 1))
          i += two ? 2 : 1
        } else { add(str(i, i + 1), i); i += 1 }
      }
      cut("", n)
      return n
    }
    _ = lex(0, nil, nil)
    var index: [Int: Int] = [:]
    var segs: [Simple] = []
    for (k, s) in out.enumerated() { if let s { index[k] = segs.count; segs.append(s) } }
    for k in segs.indices { segs[k].parent = segs[k].parent.flatMap { index[$0] } }
    return segs
  }

  public static func segments(_ cmd: String) -> [[Token]] { parse(cmd).map(\.toks) }

  static let WRAPPERS: Set<String> = ["time", "nohup", "command", "exec", "caffeinate"]
  static let KEYWORDS: Set<String> = ["!", "{", "if", "then", "else", "elif", "while", "until", "do"]
  static let assign = re("^[A-Za-z_]\\w*=")

  static func verb(_ toks: [Token]) -> Int { skip(toks.map(\.text)) }

  static func skip(_ words: [String]) -> Int {
    var i = 0
    func flags() { while i < words.count && words[i].hasPrefix("-") { i += 1 } }
    while i < words.count {
      let t = words[i]
      if assign.test(t) || KEYWORDS.contains(t) { i += 1 }
      else if t == "env" || WRAPPERS.contains(t) { i += 1; flags() }
      else if t == "nice" { i += 1; if i < words.count && words[i] == "-n" { i += 2 } else { flags() } }
      else if t == "timeout" || t == "gtimeout" { i += 1; flags(); i += 1 }
      else { break }
    }
    return min(i, words.count)
  }

  static let redirectAlone = re("^\\d*(?:>>?|<{1,3}|&>>?)$")
  static let redirectGlued = re("^\\d*(?:>|<|&>)")
  static let dirPrefix = re("^.*\\/")

  static func words(_ toks: [Token], _ from: Int) -> [String] {
    var out: [String] = []
    var i = from
    while i < toks.count {
      let t = toks[i].text
      if redirectAlone.test(t) { i += 1 }
      else if !redirectGlued.test(t) { out.append(out.isEmpty && !assign.test(t) ? dirPrefix.replace(t, "") : t) }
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

  static let SHELLS: Set<String> = ["sh", "bash", "zsh"]
  static let tmpPath = re("(?:/private)?/(?:tmp|var/folders)/[^\\s\"']*", "g")

  public static func script(_ argv: [String]) -> String? {
    guard argv.count > 2, SHELLS.contains(dirPrefix.replace(argv[0], "")), argv[1].hasPrefix("-"), argv[1].contains("c") else { return nil }
    return argv[2]
  }

  public static func exact(argv: [String]) -> String? {
    if let s = script(argv) { return exact(s) }
    return joined(argv)
  }

  public static func exact(_ cmd: String) -> String? {
    var parts: [String] = []
    var exported: [String: String] = [:]
    for toks in segments(cmd) {
      let all = words(toks, 0)
      if all.first == "export" { exported.merge(assigned(all.dropFirst())) { $1 }; continue }
      if let rest = inner(all) { return exact(argv: rest) }
      if let s = script(Array(all[skip(all)...])) {
        parts.append((settings(exported.merging(assigned(all[..<skip(all)])) { $1 }) + [exact(s) ?? s]).joined(separator: " "))
        continue
      }
      if let p = joined(all) { parts.append((settings(exported) + [p]).joined(separator: " ")) }
    }
    return parts.isEmpty ? nil : parts.joined(separator: " && ")
  }

  static func exact(words: [String]) -> String? {
    if let rest = inner(words) { return exact(argv: rest) }
    return joined(words)
  }

  static func joined(_ words: [String]) -> String? {
    var w = Array(words[skip(words)...])
    guard let first = w.first.map({ dirPrefix.replace($0, "") }), !first.isEmpty, !SETUP.contains(first) else { return nil }
    w[0] = first
    return tmpPath.replace((settings(assigned(words[..<skip(words)])) + w).joined(separator: " "), "TMP")
  }

  static let secretName = re("[Tt][Oo][Kk][Ee][Nn]|SECRET|secret|PASSW|passw|KEY|key|AUTH|auth|CRED|cred|COOKIE|cookie")

  public static func ofJob(_ name: String) -> Bool { name != "PATH" && !name.hasPrefix("HEADROOM_") }

  static func assigned<S: Sequence>(_ words: S) -> [String: String] where S.Element == String {
    var out: [String: String] = [:]
    for t in words where assign.test(t) {
      guard let eq = t.firstIndex(of: "=") else { continue }
      out[String(t[..<eq])] = String(t[t.index(after: eq)...])
    }
    return out
  }

  static func settings(_ set: [String: String]) -> [String] {
    set.keys.filter(ofJob).sorted().map { tmpPath.replace("\($0)=\(secretName.test($0) ? "***" : set[$0]!)", "TMP") }
  }

  public static func identity(argv: [String], settings set: [String: String]) -> String? {
    exact(argv: argv).map { (settings(set) + [$0]).joined(separator: " ") }
  }

  public static func before(_ command: String, _ at: Int) -> [String: String] {
    var out: [String: String] = [:]
    for toks in segments(command) {
      guard let first = toks.first, first.at < at else { break }
      let lead = toks.filter { $0.at < at }.map(\.text)
      if first.text == "export" { out.merge(assigned(lead.dropFirst())) { $1 } }
      else if toks.last!.at >= at { out.merge(assigned(lead)) { $1 } }
    }
    return out.filter { ofJob($0.key) }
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

  static func start(_ toks: [Token]) -> Int? {
    var i = 0
    while i < toks.count {
      let t = toks[i].text
      if assign.test(t) || KEYWORDS.contains(t) || t == "exec" || t == "command" { i += 1 }
      else if t == "time" { i += 1; while i < toks.count && toks[i].text.hasPrefix("-") { i += 1 } }
      else { break }
    }
    return i < toks.count ? toks[i].at : nil
  }

  static func bare(_ w: [String]) -> [String] {
    var i: Int
    if ["npx", "bunx", "pnpx"].contains(w.first ?? "") { i = 1 }
    else if w.count > 1 && ["pnpm", "yarn"].contains(w[0]) && ["dlx", "exec"].contains(w[1]) { i = 2 }
    else if w.count > 1 && w[0] == "npm" && ["exec", "x"].contains(w[1]) { i = 2 }
    else { return w }
    while i < w.count && w[i].hasPrefix("-") {
      i += 1
      if w[i - 1] == "--" { break }
      if ["-p", "--package"].contains(w[i - 1]) { i += 1 }
    }
    return i < w.count ? [dirPrefix.replace(w[i], "")] + w[(i + 1)...] : w
  }

  static let PRINTS: Set<String> = ["echo", "printf", "grep", "egrep", "fgrep", "rg", "ag", "cat", "sed", "awk", "head", "tail", "jq", "tee", "wc"]

  static func prints(_ w: [String]) -> Bool {
    guard let first = w.first else { return false }
    let second = w.count > 1 ? w[1] : ""
    return PRINTS.contains(first) || (first == "git" && ["commit", "tag", "notes"].contains(second)) || (first == "gh" && ["pr", "issue", "release", "api"].contains(second))
  }

  static let ASKING = re("\\s(?:--help|-h|--version|-version|-V|--dry|--dry-run|-showBuildSettings|-list)(?:\\s|$)")

  public static func locate(_ cmd: String?, _ types: TypeSet = defaultTypes) -> Located? {
    guard let cmd, !cmd.jsTrim.isEmpty else { return nil }
    let segs = parse(cmd)
    let info = segs.map { s -> (text: String, bare: String, at: Int?, prints: Bool) in
      let w = words(s.toks, verb(s.toks))
      return (w.joined(separator: " "), bare(w).joined(separator: " "), start(s.toks), prints(w))
    }
    func quiet(_ k: Int) -> Bool {
      var p = segs[k].parent
      while let q = p { if info[q].prints { return true }; p = segs[q].parent }
      return false
    }
    let live = segs.indices.filter { info[$0].at != nil && !quiet($0) && !ASKING.test(" " + info[$0].bare) }
    func matches(_ t: JobType, _ k: Int) -> Bool { t.match.contains { $0.test(info[k].bare) } }
    let hits = live.filter { k in types.list.contains { matches($0, k) } }.count
    for t in types.list {
      for k in live where matches(t, k) { return Located(type: t, at: info[k].at!, text: info[k].text, nested: segs[k].parent != nil, hits: hits) }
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
