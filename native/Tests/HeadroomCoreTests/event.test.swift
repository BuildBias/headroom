import Foundation
import Testing
@testable import HeadroomCore

fileprivate func read(_ text: String) -> Event? { Event(Array(text.utf8)) }
fileprivate func call(_ command: String, _ more: JSON = .emptyObject) -> Event {
  var tool: JSON = ["command": .string(command)]
  for (k, v) in more.entries { tool[k] = v }
  return read((["tool_input": tool] as JSON).stringify())!
}

@Suite struct EventTests {
  @Test("event: fields come from their own place, whatever a value or a nested object holds") func places() throws {
    let e = try #require(read(#" { "tool_response" : {"stdout":"\"session_id\":\"no\" \\","session_id":"no","a":[{"b":"]}"},[1,2]]}, "session_id" : "s-1" , "tool_input":{"command":"a \"b\"\n","description":"D\u00e9 \"x\"","timeout":5,"x":{"command":"no"}},"n":1.5e3,"t":true,"z":null} "#))
    #expect(e["session_id"] == "s-1")
    #expect([e["n"], e["t"], e["z"], e["missing"], e["tool_response"], e["tool_input"]] == [1500, true, nil, nil, nil, nil])
    #expect(e.input("command") == "a \"b\"\n")
    #expect(e.input("x") == nil)
    #expect(e.written("description") == #"D\u00e9 \"x\""#)
    #expect(e.question["tool_input"] == ["command": "a \"b\"\n", "description": "Dé \"x\"", "timeout": 5, "run_in_background": nil])
    #expect(read(#"{"session_id":"a","session\u005fid":"b"}"#)?["session_id"] == "b")
    #expect(read(#"{"a":"\\\\","b":"c\\\"d"}"#)?["b"] == "c\\\"d")
  }

  @Test("event: cut, broken and deeply nested input is refused or read without a crash") func broken() {
    let whole = #"{"session_id":"s-1","tool_input":{"command":"ls","description":"List"},"a":[1,{"b":"\\"}]}"#
    #expect(read(whole) != nil)
    for n in 0..<whole.count { #expect(read(String(whole.prefix(n))) == nil, "\(n)") }
    for t in ["", "null", "[]", "not json", "{}x", "{\"a\"}", "{\"a\":}", "{\"a\":1,}", "{,}"] { #expect(read(t) == nil, "\(t)") }
    let deep = String(repeating: "[", count: 500_000) + String(repeating: "]", count: 500_000)
    let e = read("{\"tool_input\":{\"command\":\(deep)},\"session_id\":\"s\",\"x\":\(deep)}")
    #expect(e?["session_id"] == "s" && e?["x"].isNull == true && e?.input("command").isNull == true)
  }

  @Test("event: ids of other characters or lengths are no ids") func ids() {
    func id(_ v: JSON) -> String? { read((["agent_id": v] as JSON).stringify())!.agent }
    #expect(id("a.b:c-d_e") == "a.b:c-d_e" && id(.string(String(repeating: "a", count: 80))) != nil)
    for v in ["", "a b", "../x", "é", 5, nil, .string(String(repeating: "a", count: 81))] as [JSON] { #expect(id(v) == nil) }
    #expect(read(#"{"agent_id":"a.b"}"#)?.caller == nil)
    #expect(Tell.validSid("a\n") == nil && Tell.validSid(String(repeating: "a", count: 65)) == nil && Tell.validSid("aZ09_-") != nil)
  }

  @Test("door: only commands with a keyword are asked about, a headroom run line when it has a description and no --label") func wakes() {
    for c in COMMANDS.filter({ Types.locate($0, Types.defaultTypes) != nil }) where !Hook.HOOK_KEYWORDS.contains(where: c.contains) { Issue.record("\(c)") }
    for c in ["cargo build", "x && npm test", "bun test", "swift build"] { #expect(Hook.wakes(call(c)), "\(c)") }
    for c in ["", "ls -la", "cat test/a.test.js", "git commit -m 'fix test'", "bun", "swiftly"] { #expect(!Hook.wakes(call(c, ["description": "npm"])), "\(c)") }
    let run = "\"/x/headroom\" run"
    #expect(Hook.wakes(call("\(run) -- npm test", ["description": "Test"])))
    #expect(!Hook.wakes(call("\(run) -- npm test")))
    #expect(!Hook.wakes(call("\(run) --label a -- npm test", ["description": "Test"])))
    #expect(!Hook.wakes(call("node headroom.mjs board", ["description": "Board"])))
    #expect(Hook.wakes(call("A=1 \(run) --label a -- npm test")))
    #expect(!Hook.wakes(read(#"{"tool_input":{"description":"npm test"}}"#)!))
  }

  @Test("print: one pass counts what a count per class gives") func prints() {
    for c in ["", "ls", "echo \"it's\" \\n\n\t\u{1}", "écho 日本 😀 -- 42"] {
      let bytes = Array(JSON.string(c).stringify().utf8.dropFirst().dropLast())
      let want = [bytes.count] + Shell.CLASSES.map { k in bytes.filter { Array(k.utf8).contains($0) }.count + 1 }
      #expect(Shell.print(c) == want.map(String.init).joined(separator: "."))
    }
  }

  @Test("mailbox: several writers and readers at once deliver every line once") func mailbox() throws {
    let dir = NSTemporaryDirectory() + "headroom-box-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: dir) }
    try mkdirp(dir)
    let box = dir + "/s", writers = DispatchGroup()
    var got: [String] = []
    for w in 0..<4 {
      writers.enter()
      Thread.detachNewThread {
        for i in 0..<500 { try? Tell.append(box, "headroom: \(w) \(i)") }
        writers.leave()
      }
    }
    while writers.wait(timeout: .now() + 0.001) == .timedOut { got += Tell.take(box) ?? [] }
    got += Tell.take(box) ?? []
    #expect(got.count == 2000 && Set(got).count == 2000)
    for w in 0..<4 { #expect(got.filter { $0.hasPrefix("headroom: \(w) ") } == (0..<500).map { "headroom: \(w) \($0)" }) }
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir) == [])
  }
}
