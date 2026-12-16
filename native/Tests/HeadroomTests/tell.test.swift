import Foundation
import Testing
import HeadroomCore

@Suite struct TellTests {
  static let ROOT = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path

  static func setup(_ config: JSON = ["queue": ["stallSeconds": 1, "sampleSeconds": 0.25]]) throws -> HeadroomTests.RunEnv {
    var r = try HeadroomTests.runEnv()
    try writeText(r.dir + "/config.json", config.stringify())
    try mkdirp(r.dir + "/home")
    r.env["HEADROOM_CONFIG"] = r.dir + "/config.json"
    r.env["HOME"] = r.dir + "/home"
    r.env["HEADROOM_NO_FETCH"] = "1"
    return r
  }

  static func hook(_ r: HeadroomTests.RunEnv, _ script: String, _ input: JSON, shell: String = "/bin/sh", args: [String] = []) throws -> HeadroomTests.Out {
    try HeadroomTests.exec([ROOT + "/hooks/" + script] + args, r.env.merging(["HEADROOM_BIN": HeadroomTests.binary]) { $1 }, r.dir, input.stringify(), exe: shell)
  }

  static func liveMark(_ r: HeadroomTests.RunEnv, _ name: String) throws {
    try mkdirp(r.state + "/owned")
    let start = (Native.startTime(getpid())! / 1000).rounded(.down)
    try writeText(r.state + "/owned/" + name, "\(getpid()) \(jsNumber(start))\n")
  }

  static func pretool(_ r: HeadroomTests.RunEnv, _ sid: String, agent: String? = nil) throws -> String {
    var input: JSON = ["session_id": .string(sid), "hook_event_name": "PreToolUse", "cwd": .string(r.dir), "tool_name": "Bash", "tool_input": ["command": "ls -la"], "tool_use_id": "toolu_1"]
    if let agent { input["agent_id"] = .string(agent) }
    return try hook(r, "pretool.sh", input).stdout
  }

  static func context(_ out: String) throws -> String { try JSON.parse(out)["hookSpecificOutput"]["additionalContext"].jsText }

  @Test("b_run_stderr: a stalled run's lines reach its session on the next hook, once, and no other session") func stalledReachesOwner() throws {
    let r = try Self.setup()
    defer { try? FileManager.default.removeItem(atPath: r.dir) }
    let run = try r.run(["run", "--session", "own-1", "--type", "other", "--label", "slow \"one\"", "--", "sleep", "2"])
    #expect(run.code == 0)
    #expect(run.stderr.contains("used almost no CPU"), "\(run.stderr)")
    #expect(try Self.pretool(r, "other-2") == "")
    let told = try Self.context(try Self.pretool(r, "own-1")).components(separatedBy: "\n")
    let project = basename(r.dir)
    #expect(told.count == 2, "\(told)")
    #expect(re("^headroom: your other 'slow 'one'' in \(project) used almost no CPU for \\d+s: it may be stalled; slot freed, Headroom leaves it running$").test(told[0]), "\(told)")
    #expect(re("^headroom: your other 'slow 'one'' in \(project) finished: exit 0, took \\d+s, peak \\d+ MB, waited \\d+s$").test(told.last ?? ""), "\(told)")
    #expect(try Self.pretool(r, "own-1") == "")
    let db = try Store.open(r.state)
    defer { db.close() }
    #expect(try db.prepare("SELECT kind FROM jobtold ORDER BY kind").all().map { $0["kind"] } == ["finished", "stalled1"])
    #expect(!fileExists(r.state + "/owned/own-1.1"))
  }

  @Test("owner from CLAUDE_CODE_SESSION_ID; the Bash call's record gives agent and background; foreground runs stay on stderr") func ownerInferred() throws {
    let r = try Self.setup()
    defer { try? FileManager.default.removeItem(atPath: r.dir) }
    let me = ProcessInfo.processInfo.processIdentifier
    let t = Int(nowMs() / 1000)
    try mkdirp(r.state + "/now")
    func record(_ sid: String, _ agent: String, _ bg: Int, _ at: Int) throws {
      try writeText(r.state + "/now/" + sid, "\(at - 1) \(me) older\t: =toolu_0 - 0\n\(at) \(me) Run it\t: =toolu_1 \(agent) \(bg)\n")
    }
    try record("sess-fg", "-", 0, t - 6)
    #expect(try r.run(["run", "--type", "other", "--", "true"], ["CLAUDE_CODE_SESSION_ID": "sess-fg"]).code == 0)
    #expect(!fileExists(r.state + "/tell/sess-fg"))
    try record("sess-bg", "agent-7", 1, t - 4)
    #expect(try r.run(["run", "--type", "other", "--", "true"], ["CLAUDE_CODE_SESSION_ID": "sess-bg"]).code == 0)
    #expect(!fileExists(r.state + "/tell/sess-bg"))
    try record("sess-any", "agent-8", 1, t)
    #expect(try r.run(["run", "--type", "other", "--", "true"]).code == 0)
    #expect((readText(r.state + "/tell/sess-any@agent-8") ?? "").contains("finished: exit 0"))
    try mkdirp(r.state + "/events")
    try writeText(r.state + "/events/sess-any", "\(t) \(me) SubagentStop\t: a=agent-8\n")
    #expect(try r.run(["run", "--type", "other", "--", "true"]).code == 0)
    #expect((readText(r.state + "/tell/sess-any") ?? "").contains("finished: exit 0"))
    let led = try r.ledger()
    #expect(led.map { $0["session"] } == ["sess-fg", "sess-bg", "sess-any", "sess-any"])
    #expect(try Self.pretool(r, "sess-bg") == "")
    #expect(try Self.context(try Self.pretool(r, "sess-bg", agent: "agent-7")).contains("finished: exit 0"))
  }

  @Test("lost and gave-up jobs tell their owner once; a sweep drops owned marks of gone jobs") func lostAndGaveUp() throws {
    let r = try Self.setup()
    defer { try? FileManager.default.removeItem(atPath: r.dir) }
    let db = try Store.open(r.state)
    let now = nowMs()
    try db.prepare("INSERT INTO jobs (state, type, heavy, label, project, session, pid, pid_start, arrived_at, started_at, heartbeat) VALUES ('running', 'build', 1, 'b', 'p', 'sess-lost', 999999, 1, ?, ?, ?)")
      .run(.number(now), .number(now), .number(now))
    try mkdirp(r.state + "/owned")
    try writeText(r.state + "/owned/sess-lost.1", "")
    try writeText(r.state + "/owned/sess-gone.77", "")
    try Store.sweep(db, now)
    try Store.sweep(db, now)
    #expect(readText(r.state + "/tell/sess-lost") == "headroom: your build 'b' in p was lost: its headroom run ended without recording it; its processes may still run (headroom board)\n")
    #expect((try? FileManager.default.contentsOfDirectory(atPath: r.state + "/owned")) == [])
    try db.prepare("INSERT INTO jobs (state, type, heavy, label, project, pid, pid_start, arrived_at, started_at, heartbeat) VALUES ('running', 'xcode', 1, 'holder', 'p', ?, ?, ?, ?, ?)")
      .run(.number(Double(getpid())), JSON(Native.startTime(getpid())), .number(now), .number(now), .number(nowMs()))
    db.close()
    var busy = try JSON.parse(HeadroomTests.HEALTHY)
    busy["readings"]["memory"]["availableMB"] = 1000
    try writeText(r.dir + "/busy.json", busy.stringify())
    let held = try r.run(["run", "--session", "sess-wait", "--type", "xcode", "--max-wait", "0.5", "--", "true"], ["HEADROOM_FAKE_READING": r.dir + "/busy.json"])
    #expect(held.code == 75)
    let line = readText(r.state + "/tell/sess-wait") ?? ""
    #expect(re("^headroom: your xcode in \(basename(r.dir)) gave up after \\d+s waiting \\(--max-wait 0\\.5\\) without running: ").test(line), "\(line)")
  }

  @Test("delivery: PostToolUse and UserPromptSubmit hand lines over once; a subagent's lines go back to the main session when it stops") func delivery() throws {
    let r = try Self.setup()
    defer { try? FileManager.default.removeItem(atPath: r.dir) }
    try mkdirp(r.state + "/tell")
    try writeText(r.state + "/tell/s-1@ag-1", "headroom: sub line\n")
    try writeText(r.state + "/tell/s-1", "headroom: main line\n")
    let post = try Self.hook(r, "event.sh", ["session_id": "s-1", "hook_event_name": "PostToolUse", "tool_use_id": "toolu_9", "agent_id": "ag-1"], shell: "/bin/bash")
    #expect(try JSON.parse(post.stdout)["hookSpecificOutput"] == ["hookEventName": "PostToolUse", "additionalContext": "headroom: sub line"])
    #expect(try Self.hook(r, "event.sh", ["session_id": "s-1", "hook_event_name": "PostToolUse", "tool_use_id": "toolu_9", "agent_id": "ag-1"], shell: "/bin/bash").stdout == "")
    let prompt = try Self.hook(r, "tell.sh", ["session_id": "s-1", "hook_event_name": "UserPromptSubmit", "prompt": "hi"], shell: "/bin/bash")
    #expect(try JSON.parse(prompt.stdout)["hookSpecificOutput"] == ["hookEventName": "UserPromptSubmit", "additionalContext": "headroom: main line"])
    try writeText(r.state + "/tell/s-1@ag-2", "headroom: late sub line\n")
    #expect(try Self.hook(r, "event.sh", ["session_id": "s-1", "hook_event_name": "SubagentStop", "agent_id": "ag-2"], shell: "/bin/bash").stdout == "")
    #expect(readText(r.state + "/tell/s-1") == "headroom: late sub line\n")
    #expect(!fileExists(r.state + "/tell/s-1@ag-2"))
    let start = try Self.hook(r, "session-start.sh", ["session_id": "s-1", "hook_event_name": "SessionStart"])
    #expect(start.stdout.contains("\nheadroom: late sub line\n"), "\(start.stdout)")
    #expect(!fileExists(r.state + "/tell/s-1"))
  }

  @Test("Stop wakes an idle session: waits while it owns a job, exits 2 with the lines, one waiter per session") func stopWakes() throws {
    let r = try Self.setup()
    defer { try? FileManager.default.removeItem(atPath: r.dir) }
    let stop: JSON = ["session_id": "s-9", "hook_event_name": "Stop"]
    let t0 = nowMs()
    #expect(try Self.hook(r, "tell.sh", stop, shell: "/bin/bash", args: ["600"]).code == 0)
    #expect(nowMs() - t0 < 5000)
    try mkdirp(r.state + "/tell")
    try Self.liveMark(r, "s-9.3")
    let path = r.state + "/tell/s-9"
    DispatchQueue.global().asyncAfter(deadline: .now() + 1) { try? writeText(path, "headroom: your build in p finished: exit 0\n") }
    let second = DispatchSemaphore(value: 0)
    var other: HeadroomTests.Out? = nil
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) {
      other = try? Self.hook(r, "tell.sh", stop, shell: "/bin/bash", args: ["600"])
      second.signal()
    }
    let woke = try Self.hook(r, "tell.sh", stop, shell: "/bin/bash", args: ["600"])
    second.wait()
    let both = [woke, other].compactMap { $0 }
    #expect(both.map(\.code).sorted() == [0, 2])
    #expect(both.first { $0.code == 2 }?.stderr == "headroom: your build in p finished: exit 0\n")
    #expect(!fileExists(path) && !fileExists(path + ".wait"))
  }

  @Test("Stop waiter: a bare, dead or reused-pid mark ends it at once; a live job keeps it until its own deadline, derived from the hook timeout") func stopEnds() throws {
    let r = try Self.setup()
    defer { try? FileManager.default.removeItem(atPath: r.dir) }
    let stop: JSON = ["session_id": "s-8", "hook_event_name": "Stop"]
    try mkdirp(r.state + "/owned")
    for text in ["", "999999 1700000000\n", "\(getpid()) 1700000000\n"] {
      try writeText(r.state + "/owned/s-8.3", text)
      let t = nowMs()
      let o = try Self.hook(r, "tell.sh", stop, shell: "/bin/bash", args: ["600"])
      #expect(o.code == 0 && nowMs() - t < 5000, "\(text) \(nowMs() - t)")
      #expect(!fileExists(r.state + "/owned/s-8.3"))
    }
    try Self.liveMark(r, "s-8.3")
    var t = nowMs()
    #expect(try Self.hook(r, "tell.sh", stop, shell: "/bin/bash").code == 0)
    #expect(nowMs() - t < 5000)
    t = nowMs()
    #expect(try Self.hook(r, "tell.sh", stop, shell: "/bin/bash", args: ["9"]).code == 0)
    #expect(nowMs() - t >= 4000 && nowMs() - t < 30000)
    #expect(!fileExists(r.state + "/tell/s-8.wait"))
  }
}
