import Foundation
import Testing
@testable import HeadroomCore

fileprivate func re(_ source: String, _ flags: String = "") -> JSRegExp { try! JSRegExp(source, flags) }

fileprivate let ROOT = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
fileprivate let PRETOOL = ROOT + "/hooks/pretool.sh"
fileprivate let EVENT = ROOT + "/hooks/event.sh"
fileprivate let SID = "5e5510aa-1234-4cde-9abc-1234567890ab"

fileprivate func tmp() throws -> String {
  let d = NSTemporaryDirectory() + "headroom-sess-" + UUID().uuidString
  try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
  return d
}

fileprivate func fresh(_ dir: String, _ name: String) throws -> String {
  let p = dir + "/" + name
  try FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
  return p
}

fileprivate func put(_ p: String, _ text: String) throws { try Data(text.utf8).write(to: URL(fileURLWithPath: p)) }
fileprivate func get(_ p: String) -> String { readText(p) ?? "" }
fileprivate func mkdir(_ p: String) throws { try FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true) }
fileprivate func ls(_ p: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: p)) ?? []).sorted() }

fileprivate func setMtime(_ p: String, _ s: Double) {
  let sec = s.rounded(.down)
  let tv = timeval(tv_sec: Int(sec), tv_usec: Int32((s - sec) * 1e6))
  var both = [tv, tv]
  utimes(p, &both)
}

fileprivate struct ShOut { var status: Int32; var stdout: String; var stderr: String }


fileprivate func spawn(_ args: [String], _ input: String, _ extra: [String: String]) throws -> ShOut {
  let p = Process()
  p.executableURL = URL(fileURLWithPath: "/bin/sh")
  p.arguments = args
  var env = ProcessInfo.processInfo.environment
  for (k, v) in extra { env[k] = v }
  p.environment = env
  let io = NSTemporaryDirectory() + "headroom-io-" + UUID().uuidString
  try FileManager.default.createDirectory(atPath: io, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(atPath: io) }
  try Data(input.utf8).write(to: URL(fileURLWithPath: io + "/in"))
  FileManager.default.createFile(atPath: io + "/out", contents: nil)
  FileManager.default.createFile(atPath: io + "/err", contents: nil)
  let i = try FileHandle(forReadingFrom: URL(fileURLWithPath: io + "/in"))
  let o = try FileHandle(forWritingTo: URL(fileURLWithPath: io + "/out"))
  let e = try FileHandle(forWritingTo: URL(fileURLWithPath: io + "/err"))
  defer { try? i.close(); try? o.close(); try? e.close() }
  p.standardInput = i
  p.standardOutput = o
  p.standardError = e
  try p.run()
  bound(p)
  p.waitUntilExit()
  let out = FileManager.default.contents(atPath: io + "/out") ?? Data()
  let err = FileManager.default.contents(atPath: io + "/err") ?? Data()
  return ShOut(status: p.terminationStatus, stdout: String(decoding: out, as: UTF8.self), stderr: String(decoding: err, as: UTF8.self))
}

fileprivate func run(_ script: String, _ input: String, _ state: String, _ extra: [String: String] = [:]) throws -> ShOut {
  var env = ["HEADROOM_STATE": state, "HEADROOM_NODE": "", "HEADROOM_BIN": builtBinary]
  for (k, v) in extra { env[k] = v }
  return try spawn(["-c", "bash \"\(script)\""], input, env)
}

fileprivate func pre(_ input: String, _ state: String) throws -> ShOut {
  try spawn([PRETOOL], input, ["HEADROOM_STATE": state, "HEADROOM_NODE": "", "HEADROOM_BIN": builtBinary])
}

fileprivate func merged(_ a: JSON, _ b: JSON) -> JSON {
  var o = a
  for (k, v) in b.entries { o[k] = v }
  return o
}

fileprivate func common(_ more: JSON = .emptyObject) -> JSON {
  merged(["session_id": .string(SID), "transcript_path": .string("/x/p/\(SID).jsonl"), "cwd": "/Users/me/Code/shop", "permission_mode": "default"], more)
}

fileprivate func ok(_ r: ShOut) -> Bool { r.status == 0 && r.stdout == "" && r.stderr == "" }

fileprivate let AT: Double = 1800000000000
fileprivate let T = AT / 1000
fileprivate let PS = """
  PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM
 4000     1  4000    05:00:00   1:00.00   2.0 204800 claude
 4100  4000  4100       00:29   0:00.10   0.0   2048 /bin/zsh
 4101  4100  4100       00:28   0:05.00  50.0 102400 node
 4200  4000  4200       03:19   0:00.10   0.0   2048 /bin/zsh
 4201  4200  4200       03:18   0:01.00   3.0  51200 node
 4300  4000  4300       04:59   0:00.10   0.0   2048 /bin/zsh
 4301  4300  4300       00:03   0:00.00   0.0    512 sleep
 4500  4000  4500       01:39   0:00.10   0.0   2048 /bin/zsh
 4501  4500  4500       01:38   0:00.10   0.0  10240 node
 6000     1  6000    01:00:00   0:10.00   1.0 102400 claude

"""

fileprivate func rec(_ dt: Double, _ name: String, _ u: String, _ agent: String = "-", _ bg: Int = 0) -> String {
  "\((T - dt).js) 4000 \(name)\t: =\(u) \(agent) \(bg)"
}

fileprivate let NOW_LINES = [
  rec(100, "Build it", "toolu_1"),
  rec(30, "Run tests", "toolu_2"),
  rec(60, "Ask first", "toolu_3", "aX"),
  rec(50, "Denied one", "toolu_4"),
  rec(40, "Quick one", "toolu_5"),
  rec(200, "Server", "toolu_6", "-", 1),
  rec(300, "", "toolu_7", "aY"),
  "\((T - 100).js) 4000 Old style line\t:",
].joined(separator: "\n") + "\n"

fileprivate let EVENT_LINES = [
  "\((T - 400).js) 4000 SubagentStart\t: a=aX t=general-purpose",
  "\((T - 350).js) 4000 SubagentStart\t: a=aY t=Explore",
  "\((T - 340).js) 4000 SubagentStart\t: a=aS t=Explore",
  "\((T - 330).js) 4000 SubagentStop\t: a=aS t=Explore",
  "\((T - 199).js) 4000 PostToolUse\t: u=toolu_6 d=40",
  "\((T - 90).js) 4000 PostToolUse\t: u=toolu_1 d=10000",
  "\((T - 39).js) 4000 PostToolUse\t: u=toolu_5 d=300",
  "\((T - 5).js) 4000 Notification\t: n=permission_prompt",
].joined(separator: "\n") + "\n"

fileprivate func fixture(_ dir: String, _ name: String, title: String? = "Fix checkout flow with a title that is far too long to show in a thin side column") throws -> (state: String, root: String, folder: String) {
  let state = try fresh(dir, "\(name)/state"), root = try fresh(dir, "\(name)/projects")
  let folder = root + "/-Users-me-Code-shop/" + SID
  try mkdir(folder + "/subagents")
  if let title { try put(folder + "/custom-title.json", (["customTitle": .string(title), "by": "host"] as JSON).stringify()) }
  func sub(_ id: String, _ meta: JSON, _ ageS: Double) throws {
    let f = folder + "/subagents/agent-\(id).jsonl"
    try put(f, "{\"never\":\"parsed\"}\n")
    try put(folder + "/subagents/agent-\(id).meta.json", meta.stringify())
    let t = (AT - ageS * 1000) / 1000
    setMtime(f, t)
    setMtime(folder + "/subagents/agent-\(id).meta.json", t - 60)
  }
  try sub("aX", ["agentType": "general-purpose", "description": "Server: stay up under load", "model": "opus", "effort": "medium", "toolUseId": "toolu_x"], 20)
  try sub("aY", ["agentType": "Explore", "description": "Find the slow query"], 400)
  try sub("aQ", ["agentType": "general-purpose", "description": "Started before the hooks"], 30)
  try sub("aS", ["description": "Stopped one"], 10)
  try sub("aOld", ["description": "Long done"], 1200)
  for d in ["now", "events", "sessions"] { try mkdir(state + "/" + d) }
  try put(state + "/now/" + SID, NOW_LINES)
  try put(state + "/events/" + SID, EVENT_LINES)
  try put(state + "/sessions/" + SID, "4000\t\(folder).jsonl\t/Users/me/Code/shop\n")
  return (state, root, folder)
}

fileprivate func pick(_ o: JSON, _ keys: [String]) -> JSON { .array(keys.map { o[$0] }) }

@Suite struct SessionsTests {
  @Test("pretool.sh records tool_use_id, agent and background on the same line, and the session file once")
  func pretoolRecords() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = try fresh(dir, "pre")
    let r1 = try pre(merged(common(["hook_event_name": "PreToolUse"]), ["tool_name": "Bash", "tool_input": ["command": "npm run dev &", "description": "Start server", "run_in_background": true], "tool_use_id": "toolu_A1"]).stringify(), state)
    let r2 = try pre(merged(common(["cwd": "/elsewhere", "agent_id": "a82a8ff4f958e35d4", "agent_type": "general-purpose", "hook_event_name": "PreToolUse"]), ["tool_name": "Bash", "tool_input": ["command": "ls \"\\\"tool_use_id\\\":\\\"toolu_FAKE\\\"\""], "tool_use_id": "toolu_A2"]).stringify(), state)
    for r in [r1, r2] { #expect(ok(r)) }
    let pid = Double(getpid())
    let recs = Now.parseNames(get(state + "/now/" + SID))
    #expect(JSON(recs.map { pick($0, ["name", "u", "agentId", "bg", "ppid"]) }) == [
      ["Start server", "toolu_A1", nil, true, .number(pid)],
      [nil, "toolu_A2", "a82a8ff4f958e35d4", false, .number(pid)],
    ])
    let raw = get(state + "/now/" + SID)
    #expect(!re("npm run|FAKE|ls ").test(raw))
    #expect(Sessions.parseSession(get(state + "/sessions/" + SID)) == ["ppid": .number(pid), "transcript": .string("/x/p/\(SID).jsonl"), "cwd": "/Users/me/Code/shop"])
    let big = String(repeating: "x", count: 48000)
    let r3 = try pre(merged(common(["hook_event_name": "PreToolUse"]), ["tool_name": "Bash", "tool_input": ["command": .string(big), "description": "Big one"], "tool_use_id": "toolu_A3"]).stringify(), state)
    #expect(r3.status == 0)
    #expect(Now.parseNames(get(state + "/now/" + SID)).last?["u"] == "toolu_A3")
  }

  @Test("event.sh writes one line per event with ids and counts only, never content")
  func eventLines() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = try fresh(dir, "ev")
    let secret = "SECRET_OUTPUT \"tool_use_id\":\"toolu_FAKE\" \"agent_id\":\"fake\" \"duration_ms\":99 \\ \n"
    let inputs: [JSON] = [
      merged(common(["hook_event_name": "PostToolUse"]), ["tool_name": "Bash", "tool_input": ["command": "cat SECRET_CMD"], "tool_response": ["stdout": .string(secret), "stderr": ""], "tool_use_id": "toolu_B1", "duration_ms": 1234]),
      merged(common(["hook_event_name": "PostToolUseFailure", "agent_id": "aaa111", "agent_type": "general-purpose"]), ["tool_name": "Bash", "tool_input": ["command": "false"], "error": "SECRET_ERROR", "tool_use_id": "toolu_B2"]),
      merged(common(["hook_event_name": "SubagentStart"]), ["agent_id": "aaa111", "agent_type": "agent-protocols:code-reviewer"]),
      merged(common(["hook_event_name": "SubagentStop"]), ["agent_id": "aaa111", "agent_type": "general-purpose", "agent_transcript_path": "/x/SECRET_PATH.jsonl", "last_assistant_message": "SECRET_MESSAGE"]),
      merged(common(["hook_event_name": "Notification"]), ["notification_type": "permission_prompt", "message": "SECRET_MESSAGE wants to run", "title": "SECRET_TITLE"]),
      merged(common(["hook_event_name": "SessionEnd"]), ["reason": "clear"]),
      merged(common(["hook_event_name": "UserPromptSubmit"]), ["prompt": "SECRET_PROMPT"]),
    ]
    for i in inputs { #expect(ok(try run(EVENT, i.stringify(), state))) }
    let text = get(state + "/events/" + SID)
    #expect(!re("SECRET|FAKE|fake|d=99|clear|cat |shop").test(text))
    let ev = Sessions.parseEvents(text).map { e -> JSON in
      var x = e
      for k in ["t", "i", "ppid"] { x.remove(k) }
      return x
    }
    #expect(JSON(ev) == [
      ["event": "PostToolUse", "toolUseId": "toolu_B1", "durationMs": 1234],
      ["event": "PostToolUseFailure", "toolUseId": "toolu_B2", "agentId": "aaa111", "agentType": "general-purpose", "failed": true],
      ["event": "SubagentStart", "agentId": "aaa111", "agentType": "agent-protocols:code-reviewer"],
      ["event": "SubagentStop", "agentId": "aaa111", "agentType": "general-purpose"],
      ["event": "Notification", "notification": "permission_prompt"],
      ["event": "SessionEnd"],
    ])
  }

  @Test("event.sh copes with a 5 MB input whose ids sit at either end in under 1 s of CPU, and with broken input")
  func eventBig() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = try fresh(dir, "big")
    let out = String(repeating: "line \"quoted\" \\ \"tool_use_id\":\"toolu_FAKE\" é\n", count: 110000)
    let tail = merged(common(["agent_id": "abc", "hook_event_name": "PostToolUse"]), ["tool_name": "Bash", "tool_input": ["command": "x"], "tool_response": ["stdout": .string(out)], "tool_use_id": "toolu_TAIL", "duration_ms": 77]).stringify()
    let head = (["tool_use_id": "toolu_HEAD", "session_id": .string(SID), "hook_event_name": "PostToolUse", "tool_response": ["stdout": .string(out)], "duration_ms": 5] as JSON).stringify()
    #expect(tail.jsLength > 5_000_000)
    var times: [Double] = []
    for input in [tail, head] {
      let tf = dir + "/time-\(times.count)"
      let r = try spawn(["-c", "/usr/bin/time -p -o \"\(tf)\" bash \"\(EVENT)\""], input, ["HEADROOM_STATE": state, "HEADROOM_NODE": "", "HEADROOM_BIN": builtBinary])
      let cpu = (readText(tf) ?? "").components(separatedBy: "\n").compactMap { l -> Double? in
        let p = l.split(separator: " ")
        return p.count == 2 && (p[0] == "user" || p[0] == "sys") ? Double(p[1]) : nil
      }
      #expect(cpu.count == 2)
      times.append(cpu.reduce(0, +) * 1000)
      #expect(ok(r))
    }
    #expect(times.max()! < 1000, "\(times)")
    let ev = Sessions.parseEvents(get(state + "/events/" + SID))
    #expect(JSON(ev.map { pick($0, ["toolUseId", "agentId", "durationMs"]) }) == [["toolu_TAIL", "abc", 77], ["toolu_HEAD", nil, 5]])
    for input in ["", "not json", "{\"session_id\":\"../etc\",\"hook_event_name\":\"SessionEnd\"}", "{\"session_id\":\"\(SID)\",\"hook_event_name\":\"Bogus\"}", "{\"session_id\":\"\(SID)\",\"hook_event_name\":\"PostToolUse\",\"tool_use_id\":\"bad id\"}"] {
      #expect(ok(try run(EVENT, input, state)))
    }
    #expect(ls(state + "/events") == [SID])
    #expect(Sessions.parseEvents(get(state + "/events/" + SID)).count == 3)
    let ro = try fresh(dir, "ro")
    chmod(ro, 0o555)
    defer { chmod(ro, 0o755) }
    let r = try run(EVENT, tail.jsSlice(0, 2000) + "\"}", ro)
    #expect(ok(r))
    #expect(ls(ro) == [])
  }

  @Test("event.sh trims its file past 32 KB but keeps subagent and session-end lines")
  func eventTrim() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = try fresh(dir, "trim")
    try mkdir(state + "/events")
    let t = (Date().timeIntervalSince1970).rounded(.down)
    var lines = ["\(t.js) 1 SubagentStart\t: a=keepme t=general-purpose"]
    for i in 0..<700 { lines.append("\(t.js) 1 PostToolUse\t: u=toolu_\(String(i).padStart(30, "0")) d=1") }
    try put(state + "/events/" + SID, lines.joined(separator: "\n") + "\n")
    var ev: [JSON] = [], i = 0
    repeat {
      _ = try run(EVENT, merged(common(["hook_event_name": "PostToolUse"]), ["tool_use_id": .string("toolu_N\(i)")]).stringify(), state)
      ev = Sessions.parseEvents(get(state + "/events/" + SID))
      if ev.count <= 400 { break }
      i += 1
    } while i < 200
    #expect(ev.count < 400, "\(ev.count)")
    #expect(ev[0]["agentId"] == "keepme")
    #expect(ev.last?["toolUseId"] == .string("toolu_N\(i)"))
  }

  @Test("sessions: commands end by their tool_use_id, wait for permission, go stale, and sit under their subagent")
  func sessionsMain() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let (state, root, _) = try fixture(dir, "main")
    let list = Sessions.loadSessions(state, live: { $0 == 4000 }, root: root, now: AT).map { Sessions.facts($0, AT) }
    #expect(list.count == 1)
    let all = Procs.agents(Procs.parseProcs(PS), [], at: AT, sessions: list)
    let a = all[0], b = all[1]
    #expect(pick(a, ["pid", "title", "project", "session", "ended", "idle"]) == [4000, "Fix checkout flow with a title that is far too long to show…", "shop", .string(SID.jsSlice(0, 8)), false, false])
    #expect(a["waiting"] == ["kind": "permission", "ageS": 5])
    #expect(JSON(a["commands"].array.map { pick($0, ["name", "ageS", "count", "loop"]) }) == [["Server", 199, 2, false], ["Run tests", 29, 2, false]])
    #expect(JSON(a["subagents"].array.map { s -> JSON in
      [s["id"], s["description"], s["agentType"], s["lastActiveS"], s["quiet"], .array(s["commands"].array.map { pick($0, ["name", "count", "loop"]) })]
    }) == [
      ["aX", "Server: stay up under load", "general-purpose", 20, false, [["Ask first", 0, false]]],
      ["aY", "Find the slow query", "Explore", 400, false, [["sleep", 2, true]]],
      ["aQ", "Started before the hooks", "general-purpose", 30, false, []],
    ])
    #expect(pick(a["subagents"][0], ["model", "effort"]) == ["opus", "medium"])
    #expect(a["loops"]["count"] == 1)
    #expect(a["groups"].array.contains { $0["name"] == "node" && $0["count"] == 1 })
    #expect(b["idle"] == true)
    var d = Procs.leftovers(Procs.parseProcs(PS))
    d["agents"] = [a, b]
    let text = Procs.procsText(d)
    #expect(re("^ {2}claude \\(pid 4000\\) \"Fix checkout flow with a title that is far too long to show…\" in shop {2}5h old", "m").test(text))
    #expect(re("^ {4}waiting for you: a permission prompt, for 5s$", "m").test(text))
    #expect(re("^ {4}subagent \"Server: stay up under load\" \\(general-purpose, opus medium\\) {2}last active 20s ago$", "m").test(text))
    #expect(re("^ {6}\"Ask first\" {2}not through Headroom {2}running 1m, no process yet", "m").test(text))
    #expect(re("^ {6}\"sleep\" {2}not through Headroom {2}running 5m, 3 MB, 0% CPU \\(zsh sleep\\), wait loop", "m").test(text))
    #expect(!re("Build it|Denied one|Quick one|Long done|Stopped one|Old style line").test(text))
    #expect(re("^\"Fix checkout flow.*\" in shop \\(claude 4000\\): 4 commands running, 3 subagents, waiting for a permission prompt for 5s, 1 wait loop$").test(Procs.sessionLine(a)))
  }

  @Test("sessions: quiet subagents, a late process after a long permission prompt, ended sessions, no events yet")
  func sessionsMore() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let (state, root, folder) = try fixture(dir, "more", title: nil)
    try put(state + "/now/" + SID, rec(80, "Slow permit", "toolu_8", "aX") + "\n" + rec(400, "Old done", "toolu_9") + "\n")
    try put(state + "/events/" + SID, "\((T - 500).js) 4000 SubagentStart\t: a=aX\n\((T - 390).js) 4000 PostToolUse\t: u=toolu_9\n\((T - 300).js) 4000 SubagentStart\t: a=aZ\n")
    let ps = PS.jsSplit("\n").filter { !re("^ 4[1235]").test($0) }.joined(separator: "\n") + " 4400  4000  4400       00:40   0:00.10   0.0   2048 /bin/zsh\n"
    func first(_ text: String) -> JSON {
      Procs.agents(Procs.parseProcs(text), [], at: AT, sessions: Sessions.sessionFacts(state, live: { _ in true }, root: root, now: AT))[0]
    }
    var a = first(ps)
    #expect(a["title"].isNull)
    #expect(JSON(a["subagents"].array.map { s -> JSON in [s["id"], .array(s["commands"].array.map { pick($0, ["name", "count"]) }), s["quiet"], s["lastActiveS"]] }) == [
      ["aX", [["Slow permit", 1]], false, 20], ["aY", [], true, 400], ["aZ", [], false, nil], ["aQ", [], false, 30], ["aS", [], false, 10],
    ])
    let f = folder + "/subagents/agent-aQ.jsonl"
    setMtime(f, (AT - 700000) / 1000)
    a = first(ps)
    #expect(!a["subagents"].array.contains { $0["id"] == "aQ" })
    setMtime(f, (AT - 240000) / 1000)
    a = first(ps)
    let aQ = a["subagents"].array.first { $0["id"] == "aQ" } ?? .null
    #expect(pick(aQ, ["quiet", "lastActiveS"]) == [true, 240])
    try put(state + "/events/" + SID, "\((T - 500).js) 4000 SubagentStart\t: a=aX\n\((T - 2).js) 4000 SessionEnd\t:\n")
    a = first(ps)
    #expect([a["ended"], a["subagents"]["length"], a["commands"]["length"], a["waiting"]] == [true, 0, 0, nil])
    try FileManager.default.removeItem(atPath: state + "/events/" + SID)
    try put(state + "/now/" + SID, rec(20, "No events yet", "toolu_10") + "\n" + rec(5, "", "toolu_11") + "\n")
    let ps2 = PS.jsSplit("\n").filter { !re("^ 4[2345]").test($0) }.joined(separator: "\n") + "\n"
    a = first(ps2)
    #expect(a["commands"].array.map(\.jsText) == [])
    let ps3 = PS.jsSplit("\n").filter { !re("^ 4[2345]").test($0) }.joined(separator: "\n").replacingOccurrences(of: "00:29", with: "00:19").replacingOccurrences(of: "00:28", with: "00:18") + "\n"
    a = first(ps3)
    #expect(a["commands"].array.map { $0["name"].jsText } == ["No events yet"])
  }

  @Test("sessions: waiting kinds clear on later activity; prune removes ended and day-old sessions of gone agents")
  func waitingAndPrune() throws {
    func s(_ events: [String], _ records: [JSON] = []) -> JSON {
      Sessions.facts(LoadedSession(sid: "x", records: records, events: Sessions.parseEvents(events.joined(separator: "\n"))), AT)
    }
    #expect(s(["\((T - 70).js) 1 Notification\t: n=idle_prompt"])["waiting"] == ["kind": "idle", "ageS": 70])
    #expect(s(["\((T - 7).js) 1 Notification\t: n=elicitation_dialog"])["waiting"] == ["kind": "input", "ageS": 7])
    #expect(s(["\((T - 7).js) 1 Notification\t: n=permission_prompt", "\((T - 6).js) 1 PostToolUse\t: u=toolu_1"])["waiting"].isNull)
    #expect(s(["\((T - 7).js) 1 Notification\t: n=permission_prompt"], Now.parseNames("\((T - 3).js) 1 next\t: =toolu_2 - 0\n"))["waiting"].isNull)
    #expect(s(["\((T - 7).js) 1 Notification\t: n=auth_success"])["waiting"].isNull)
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = try fresh(dir, "prune")
    for d in ["now", "events", "sessions"] { try mkdir(state + "/" + d) }
    let now = nowMs(), t = (now / 1000).rounded(.down)
    func put2(_ d: String, _ sid: String, _ text: String, _ ageS: Double = 0) throws {
      try put(state + "/" + d + "/" + sid, text)
      setMtime(state + "/" + d + "/" + sid, (now - ageS * 1000) / 1000)
    }
    try put2("now", "ended", "\((t - 300).js) 111 a\t: =toolu_1 - 0\n")
    try put2("events", "ended", "\((t - 120).js) 111 SessionEnd\t:\n")
    try put2("events", "justended", "\((t - 5).js) 111 SessionEnd\t:\n")
    try put2("now", "oldgone", "\((t - 200000).js) 222 b\t:\n", 200000)
    try put2("sessions", "oldgone", "222\t/x/oldgone.jsonl\t/x\n", 200000)
    try put2("now", "oldlive", "\((t - 200000).js) 333 c\t:\n", 200000)
    try put2("sessions", "oldlivefile", "333\t/x/y.jsonl\t/x\n", 200000)
    try put2("now", "fresh", "\(t.js) 222 d\t:\n")
    #expect(try Sessions.pruneSessions(state, { $0 == 333 }, now) == 4)
    #expect(["now", "events", "sessions"].map { ls(state + "/" + $0) } == [["fresh", "oldlive"], ["justended"], ["oldlivefile"]])
    #expect(!fileExists(dir + "/nothing"))
  }

  @Test("recent: finished commands with time, failure, peaks over two readings, Headroom runs, newest first, per subagent")
  func recentFinished() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = try fresh(dir, "recent/state"), root = try fresh(dir, "recent/projects")
    for d in ["now", "events", "sessions"] { try mkdir(state + "/" + d) }
    let db = try Store.open(try fresh(dir, "recent/db"))
    defer { db.close() }
    func putAll(_ recs: [String], _ evs: [String]) throws {
      try put(state + "/now/" + SID, recs.joined(separator: "\n") + "\n")
      try put(state + "/events/" + SID, evs.joined(separator: "\n") + "\n")
    }
    func sess(_ at: Double) -> JSON { JSON(Sessions.loadSessions(state, live: { $0 == 4000 }, root: root, now: at).map { Sessions.facts($0, at) }) }
    let head = "  PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM\n 4000     1  4000    05:00:00   1:00.00   2.0 204800 claude\n"
    let early = [rec(8000, "Too old", "toolu_old"), rec(600, "Build", "toolu_a"), rec(500, "Server", "toolu_g", "-", 1)]
    let earlyEv = ["\((T - 7900).js) 4000 PostToolUse\t: u=toolu_old d=100000", "\((T - 499).js) 4000 PostToolUse\t: u=toolu_g d=40"]
    try putAll(early, earlyEv)
    let r1 = head + " 4100  4000  4100       02:30   0:00.10   0.0      0 /bin/zsh\n 4101  4100  4100       02:29   0:05.00  50.0 102400 node\n 4300  4000  4300       00:50   0:00.10   0.0      0 /bin/zsh\n 4301  4300  4300       00:49   0:01.00   5.0  51200 node\n"
    let r2 = head + " 4100  4000  4100       03:00   0:00.10   0.0      0 /bin/zsh\n 4101  4100  4100       02:59   0:05.00  20.0 307200 node\n 4300  4000  4300       01:20   0:00.10   0.0      0 /bin/zsh\n 4301  4300  4300       01:19   0:01.00  80.0  40960 node\n"
    #expect(try Recent.recordPeaks(db, Procs.parseProcs(r1), AT - 450000, sess(AT - 450000)) == 2)
    #expect(try Recent.recordPeaks(db, Procs.parseProcs(r2), AT - 420000, sess(AT - 420000)) == 2)
    try putAll(early + [rec(350, "Never seen bg", "toolu_h", "-", 1), rec(300, "Lint", "toolu_b"), rec(200, "Sub one", "toolu_s1", "aX"), rec(150, "Sub two", "toolu_s2", "aX"), rec(100, "Quick", "toolu_c"), rec(60, "Running", "toolu_r")], earlyEv + [
      "\((T - 400).js) 4000 PostToolUse\t: u=toolu_a d=200000", "\((T - 349).js) 4000 PostToolUse\t: u=toolu_h d=30", "\((T - 290).js) 4000 PostToolUseFailure\t: u=toolu_b f=1",
      "\((T - 250).js) 4000 SubagentStart\t: a=aX t=general-purpose", "\((T - 190).js) 4000 PostToolUse\t: u=toolu_s1 a=aX d=10000", "\((T - 149).js) 4000 PostToolUse\t: u=toolu_s2 a=aX d=1000", "\((T - 99).js) 4000 PostToolUse\t: u=toolu_c d=400",
    ])
    let jobId = try Store.record(db, ["type": "test-file", "session": .string(SID), "arrived_at": .number(AT - 299000), "started_at": .number(AT - 299000)], ["status": "done", "endedAt": .number(AT - 291000), "durationS": 7.5, "peakMB": 222, "exitCode": 1])
    try Store.record(db, ["type": "other", "session": "someone-else", "arrived_at": .number(AT - 299000), "started_at": .number(AT - 299000)], ["status": "done", "endedAt": .number(AT - 291000), "durationS": 1, "peakMB": 1, "exitCode": 0])
    let now = head + " 4500  4000  4500       00:59   0:00.10   0.0      0 /bin/zsh\n 4501  4500  4500       00:58   0:00.10   1.0  10240 node\n"
    let a = Procs.agents(Procs.parseProcs(now), [], at: AT, sessions: sess(AT).array, recent: try Recent.recentFn(db, AT))[0]
    #expect(a["commands"].array.map { $0["name"].jsText } == ["Running"])
    #expect(a["recent"] == [
      ["id": "toolu_c", "name": "Quick", "startedAt": .number(AT - 100000), "endedAt": .number(AT - 99000), "tookS": 0.4, "failed": false, "peakMB": nil, "peakCpu": nil, "headroom": nil],
      ["id": "toolu_b", "name": "Lint", "startedAt": .number(AT - 300000), "endedAt": .number(AT - 290000), "tookS": 7.5, "failed": true, "peakMB": 222, "peakCpu": nil, "headroom": ["jobId": JSON(jobId), "type": "test-file"]],
      ["id": "toolu_a", "name": "Build", "startedAt": .number(AT - 600000), "endedAt": .number(AT - 400000), "tookS": 200, "failed": false, "peakMB": 300, "peakCpu": 50, "headroom": nil],
      ["id": "toolu_g", "name": "Server", "startedAt": .number(AT - 500000), "endedAt": .number(AT - 420000), "tookS": 80, "failed": false, "peakMB": 50, "peakCpu": 80, "headroom": nil],
    ])
    #expect(JSON(a["subagents"].array.map { s -> JSON in [s["id"], .array(s["recent"].array.map { pick($0, ["name", "tookS", "endedAt"]) })] }) == [["aX", [["Sub two", 1, .number(AT - 149000)], ["Sub one", 10, .number(AT - 190000)]]]])
    #expect(try Recent.recordPeaks(db, Procs.parseProcs(now), AT + 2 * 86400000, sess(AT)) == 0)
    #expect(try db.prepare("SELECT COUNT(*) AS n FROM cmdpeaks").get()?["n"] == 0)
  }

  @Test("sessions: subagent commands left without a description take their program's name, running and finished")
  func unnamedSubagentCommands() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = try fresh(dir, "unnamed/state"), root = try fresh(dir, "unnamed/projects")
    for d in ["now", "events", "sessions"] { try mkdir(state + "/" + d) }
    let db = try Store.open(try fresh(dir, "unnamed/db"))
    defer { db.close() }
    let A = "a5e1c0ffee0000001"
    func putAll(_ recs: [String], _ evs: [String]) throws {
      try put(state + "/now/" + SID, recs.joined(separator: "\n") + "\n")
      try put(state + "/events/" + SID, evs.joined(separator: "\n") + "\n")
    }
    func sess(_ at: Double) -> JSON { JSON(Sessions.loadSessions(state, live: { $0 == 4000 }, root: root, now: at).map { Sessions.facts($0, at) }) }
    let start = "\((T - 120).js) 4000 SubagentStart\t: a=\(A) t=general-purpose"
    try putAll([rec(100, "", "toolu_u1", A)], [start])
    let head = "  PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM\n 4000     1  4000    05:00:00   1:00.00   2.0 204800 claude\n"
    let early = head + " 4100  4000  4100       00:30   0:00.10   0.0   2048 /bin/zsh\n 4101  4100  4100       00:29   0:05.00  90.0 102400 /usr/bin/swift-build\n"
    #expect(try Recent.recordPeaks(db, Procs.parseProcs(early), AT - 70000, sess(AT - 70000)) == 1)
    try putAll([rec(100, "", "toolu_u1", A), rec(30, "", "toolu_u2", A), rec(20, "Named by the agent", "toolu_u5", A), rec(10, "", "toolu_u3", A), rec(5, "", "toolu_u4", A)],
               [start, "\((T - 40).js) 4000 PostToolUse\t: u=toolu_u1 a=\(A) t=general-purpose d=60000"])
    try db.prepare("INSERT INTO jobs (id, state, type, heavy, project, session, cmd, pid, child_pid, arrived_at, started_at, heartbeat) VALUES (7, 'running', 'other', 0, 'shop', ?, ?, 4301, 4302, ?, ?, ?)")
      .run(.string(SID), "nice -n 19 swift test --filter IdleTests", .number(AT - 10000), .number(AT - 10000), .number(AT))
    let now = head + " 4200  4000  4200       00:30   0:00.10   0.0   2048 /bin/zsh\n 4201  4200  4200       00:29   0:02.00  40.0  51200 node\n"
      + " 4300  4000  4300       00:10   0:00.10   0.0   2048 /bin/zsh\n 4301  4300  4300       00:10   0:00.10   0.0   8192 headroom\n 4302  4301  4302       00:09   0:05.00  95.0 204800 /usr/bin/swift-test\n"
    let a = Procs.agents(Procs.parseProcs(now), try Store.queue(db)["running"].array, at: AT, sessions: sess(AT).array, recent: try Recent.recentFn(db, AT))[0]
    let sub = a["subagents"].array.first { $0["id"].asString == A }
    #expect(a["commands"] == [])
    #expect(JSON.array(sub?["commands"].array.map { pick($0, ["name", "count"]) } ?? []) == [["node", 2], ["Named by the agent", 0], ["swift test", 3], ["command", 0]])
    #expect(JSON.array(sub?["recent"].array.map { pick($0, ["id", "name", "tookS"]) } ?? []) == [["toolu_u1", "swift-build", 60]])
    #expect(!re("IdleTests|nice").test(a.stringify()))
  }

  @Test("recent: at most the set number per session and per subagent, only the last hours")
  func recentLimits() {
    var records: [JSON] = [], ends = JSONObject()
    for i in 0..<12 { records.append(["t": .number(T - 1000 + Double(i) * 10), "u": .string("m\(i)"), "name": .string("m\(i)"), "agentId": nil, "bg": false]) }
    for i in 0..<7 { records.append(["t": .number(T - 900 + Double(i) * 10), "u": .string("s\(i)"), "name": .string("s\(i)"), "agentId": "aB", "bg": false]) }
    let hours = Limits.RECENT["hours"].jsNum
    records.append(["t": .number(T - hours * 3600 - 10), "u": "gone", "name": "gone", "agentId": nil, "bg": false])
    for r in records { ends[r["u"].jsText] = ["t": .number(r["t"].jsNum + 5), "event": "PostToolUse", "durationMs": 5000] }
    ends["gone"] = ["t": .number(T - hours * 3600 - 1), "event": "PostToolUse"]
    let out = Recent.recentOf(["sid": .string(SID), "records": .array(records), "ends": .object(ends)], [["id": "m11"]], Recent.Lookup(), AT)
    #expect(out["main"].array.map { $0["id"].jsText } == ["m10", "m9", "m8", "m7", "m6", "m5", "m4", "m3"])
    #expect(out["subs"]["aB"].array.map { $0["id"].jsText } == ["s6", "s5", "s4", "s3", "s2"])
    #expect(Limits.RECENT["main"] == 8)
    #expect(Limits.RECENT["sub"] == 5)
  }
}
