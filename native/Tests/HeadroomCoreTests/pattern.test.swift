import Foundation
import Testing
@testable import HeadroomCore

fileprivate let ROOT = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
fileprivate let AGENT = (try! JSON.parse(String(contentsOfFile: ROOT + "/test/agent-commands.json", encoding: .utf8))).array.map { $0[0].jsText }
let COMMANDS = AGENT + Cases.SEED_CASES.flatMap(\.1) + Cases.PREFIX_CASES.map(\.0)

struct Dice {
  var state: UInt64
  mutating func roll(_ sides: Int) -> Int {
    state = state &* 6364136223846793005 &+ 1442695040888963407
    return Int(state >> 33) % sides
  }
  mutating func pick<T>(_ list: [T]) -> T { list[roll(list.count)] }
}

func scrambled(_ count: Int, _ seed: UInt64) -> [String] {
  let pieces = ["npm", "test", " ", " ", " ", "\t", "\n", "&&", "||", ";", "|", "&", "(", ")", "$(", "`", "\"", "'", "\\", "$", "${", "}", "{", "$((", "))", "<", ">", "<<", "<<<", "<<-", "EOF", "2>&1", ">x",
                "#", "cd", "cd code", "node", "--test", "a.test.js", "run", "build", "cargo", "sh", "-c", "A=1", "export", "nice", "-n", "timeout", "5m", "time", "env", "headroom", "--", "é", "—", "😀", "\u{A0}", "\u{2028}",
                "\u{85}", "\u{FEFF}", "/tmp/x", "/private/var/folders/a", "/usr/bin/", "..", ".", "~", "echo", "if", "then", "!", "npx", "-p", "TOKEN=x", "PATH=y", "--env", "=", "-", "\u{301}", "_", "1"]
  var dice = Dice(state: seed)
  return (0..<count).map { _ in (0...dice.roll(14)).map { _ in dice.pick(pieces) + (dice.roll(2) == 0 ? " " : "") }.joined() }
}

@Suite struct PatternTests {
  static let used: [JSRegExp] = Types.defaultTypes.list.flatMap(\.match) + [
    Types.assign, Types.redirectAlone, Types.redirectGlued, Types.dirPrefix, Types.tmpPath, Types.secretName, Types.ASKING, Hints.REDIRECT, Hints.ATTACHED, Hints.SCRIPT,
    Hook.binCallRe, Hook.cdRe, Hook.homeLike, Hook.sidRe, Hook.typeNameRe, Hook.envRe, Hook.dashes, Hook.timeoutRe, Hook.runRe, Hook.typeFlagRe,
  ]

  func compare(_ own: JSRegExp, _ subjects: [String]) throws {
    let system = try JSRegExp(own.source, own.flags)
    #expect(!system.isOwn)
    for s in subjects {
      let a = own.matchAll(s), b = system.matchAll(s), c = own.exec(s), d = system.exec(s)
      let same = own.test(s) == system.test(s) && a.map(\.groups) == b.map(\.groups) && a.map(\.index) == b.map(\.index) && c?.groups == d?.groups && c?.index == d?.index
        && own.replace(s, "<$&>") == system.replace(s, "<$&>")
      #expect(same, "\(own.source) \(s.debugDescription)")
    }
  }

  @Test("patterns that read commands match as the system's do") func used() throws {
    let subjects = COMMANDS + scrambled(1500, 17)
    for own in Self.used {
      #expect(own.isOwn, "\(own.source)")
      try compare(own, subjects)
    }
  }

  @Test("a program's folder is cut as before") func folder() throws {
    let before = try JSRegExp("^[^\\n\\r\\u2028\\u2029]*\\/")
    for s in scrambled(3000, 29) + ["", "/", "a/b\n/c", "/usr/bin/\r\nx/y"] { #expect(Hints.withoutDir(s) == before.replace(s, ""), "\(s.debugDescription)") }
  }

  @Test("every construct matches as the system's does") func constructs() throws {
    var dice = Dice(state: 5)
    let letters = ["a", "b", "c", "d", "e", "x", "y", ".", "\n", " ", "é", "npm", "1", "_", "\u{301}", "-", "/", "😀"]
    let subjects = (0..<1500).map { _ in (0...dice.roll(9)).map { _ in dice.pick(letters) }.joined() } + [""]
    for source in [#"^[\w .,;:()'+?-]{1,200}$"#, #"a|bc|d*e"#, #"(a+)(b?)c"#, #"\bnpm\b"#, #"\Bpm"#, #"x{2,3}?y"#, #"[^\W\d]+$"#, #"[a-f0-9]{4}"#, #"(?!npm)\w+ "#, #".*\."#, #"(?:ab|a)+?c"#, #"\S+=\S+\s"#, #"[$^.]"#, #"x*"#, #"\s+"#, #"^-"#] {
      let own = try JSRegExp(source, "g", quick: true)
      #expect(own.isOwn, "\(source)")
      try compare(own, subjects)
    }
  }

  @Test("an unknown construct goes to the system, a broken one is refused with the same words") func others() throws {
    for source in [#"(?<n>a)b"#, #"(a)\1"#, #"é+"#, #"(?:a?)*b"#] { #expect(!(try JSRegExp(source, quick: true).isOwn), "\(source)") }
    #expect(!(try JSRegExp("a", "i", quick: true).isOwn))
    for source in ["(", "[a", "a)", "*a"] {
      func words(_ quick: Bool) -> String? { do { _ = try JSRegExp(source, quick: quick); return nil } catch { return "\(error)" } }
      #expect(words(true) != nil && words(true) == words(false), "\(source)")
    }
  }

  @Test("times are read as the formatter reads them") func times() {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var dice = Dice(state: 9)
    for _ in 0..<2000 {
      let t = Double(dice.roll(1 << 31)) * 1000 + Double(dice.roll(1000)), s = isoString(t)
      #expect(parseISO(s) == t && f.date(from: s).map { ($0.timeIntervalSince1970 * 1000).rounded() } == t, "\(s)")
    }
    for s in ["2026-02-30T05:56:57.133Z", "2026-13-01T00:00:00.000Z", "2026-01-01T24:00:00.000Z", "2026-01-01T00:00:60.000Z", "1969-12-31T23:59:59.500Z", "2024-02-29T00:00:00.000Z", "2026-12-27T05:56:57.133+01:00", "2026-12-27", ""] {
      #expect(parseISO(s) == f.date(from: s).map { ($0.timeIntervalSince1970 * 1000).rounded() }, "\(s)")
    }
  }
}
