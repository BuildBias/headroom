import Foundation
import Testing
@testable import HeadroomCore

fileprivate let SID = "feed0000-1111-4222-8333-444455556666"
fileprivate let T0: Double = 1800000000000
fileprivate let types = Types.defaultTypes
fileprivate let defaults = Limits.defaults
fileprivate let ROOT = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
fileprivate let PRETOOL = ROOT + "/hooks/pretool.sh"

fileprivate func rx(_ s: String, _ f: String = "") -> JSRegExp { try! JSRegExp(s, f) }

fileprivate func tmp() throws -> String {
  let d = NSTemporaryDirectory() + "headroom-idle-" + UUID().uuidString
  try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
  return d
}

fileprivate func clock(_ s: Double) -> String {
  "\(Int(s / 3600))".padStart(2, "0") + ":" + "\(Int(s / 60) % 60)".padStart(2, "0") + ":" + "\(Int(s) % 60)".padStart(2, "0")
}

fileprivate func cpu(_ s: Double) -> String { "\(Int((s / 60).rounded(.down))):\(toFixed(s.truncatingRemainder(dividingBy: 60), 2).padStart(5, "0"))" }

fileprivate let PROCS: [(Double, Double, Double, Double, String)] = [
  (7000, 1, 50000, 300, "claude"),
  (7100, 7000, 11000, 0.01, "/bin/zsh"),
  (7101, 7100, 11000, 0.01, "sh"),
  (7102, 7101, 10990, 1.2, "/opt/tools/upload-symbols"),
  (7200, 7000, 50000, 2, "node"),
  (7300, 7000, 9000, 0.02, "/bin/zsh"),
  (7301, 7300, 9000, 3, "node"),
  (7400, 7000, 8000, 0.02, "/bin/zsh"),
  (7401, 7400, 8000, 0.5, "npm"),
  (7402, 7401, 8000, 100, "node"),
  (7500, 7000, 7000, 0.02, "/bin/zsh"),
  (7501, 7500, 7000, 0.3, "tail"),
  (7700, 7000, 9000, 0.02, "/bin/zsh"),
  (7701, 7700, 9000, 15, "node"),
  (7702, 7700, 9000, 0, "tail"),
  (7600, 7000, 9982, 0.01, "sh"),
  (7601, 7600, 9982, 0.35, "git"),
  (7602, 7601, 9982, 0, "sh"),
]

fileprivate func ps(_ later: Double = 0) -> String {
  "  PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM\n" + PROCS.map { pid, ppid, age, c, name in
    " \(jsNumber(pid)) \(jsNumber(ppid)) \(jsNumber(pid)) \(clock(age + later)) \(cpu(pid == 7402 || pid == 7701 ? c + later / 2 : c)) 0.0 20480 \(name)"
  }.joined(separator: "\n") + "\n"
}

fileprivate func session() -> JSON {
  Sessions.facts(LoadedSession(sid: SID, records: [], events: [], file: ["ppid": 7000, "transcript": .string("/x/\(SID).jsonl"), "cwd": "/Users/x/Project"], ppids: [7000], title: "Main"), T0 + 400000)
}

fileprivate let JOBS: [JSON] = [["id": 9, "type": "other", "state": "running", "pid": 7500, "childPid": 7501]]

fileprivate func rows(_ later: Double) -> [JSON] { Procs.agentProcs(Procs.parseProcs(ps(later))) }

fileprivate func byPid(_ rows: [JSON]) -> [Double: JSON] {
  var m: [Double: JSON] = [:]
  for r in rows { m[r["pid"].jsNum] = r }
  return m
}

fileprivate var binary: String { builtBinary }

fileprivate struct Out { var code: Int32; var stdout: String }

fileprivate func spawn(_ exe: String, _ args: [String], _ input: String, _ env: [String: String]) throws -> Out {
  let p = Process()
  p.executableURL = URL(fileURLWithPath: exe)
  p.arguments = args
  var e = ProcessInfo.processInfo.environment
  for k in ["HEADROOM_NODE", "HEADROOM_BIN", "HEADROOM_FAKE_READING", "HEADROOM_TELL", "BASH_DEFAULT_TIMEOUT_MS"] { e.removeValue(forKey: k) }
  for (k, v) in env { e[k] = v }
  p.environment = e
  let i = Pipe(), o = Pipe()
  p.standardInput = i
  p.standardOutput = o
  p.standardError = FileHandle.nullDevice
  try p.run()
  bound(p)
  i.fileHandleForWriting.write(Data(input.utf8))
  try i.fileHandleForWriting.close()
  let out = o.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  return Out(code: p.terminationStatus, stdout: String(decoding: out, as: UTF8.self))
}

@Suite struct IdleTests {
  @Test("idle: cputime unchanged across two readings marks a leftover; busy branches, listening, helpers and running work stay out") func leftovers() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir + "/a")
    defer { db.close() }
    let look: ([Double]) -> Set<Double>? = { pids in Set(pids.filter { $0 == 7301 }) }
    let first = byPid(try Idle.idleRows(db, rows(0), T0, defaults, look: look))
    #expect([first[7102]!["idleS"], first[7602]!["idleS"], first[7402]!["idleS"], first[7000]!["idleS"]] == [0, 9982, 0, .null])
    let second = try Idle.idleRows(db, rows(400), T0 + 400000, defaults, look: look)
    let at2 = byPid(second)
    #expect([at2[7102]!["idleS"], at2[7101]!["idleS"], at2[7402]!["idleS"], at2[7301]!["listen"], at2[7102]!["listen"]] == [400, 400, 0, true, false])
    let a = Procs.agents(second, JOBS, at: T0 + 400000, sessions: [session()], idleLimit: Idle.limitFn(defaults, types))[0]
    #expect(a["idleLeft"].array.map { x in JSON([x["name"], x["pid"], x["idleS"], x["limitS"], x["count"], x["sid"]]) }
            == [["upload-symbols", 7102, 400, 360, 1, .string(SID)], ["git", 7601, 400, 360, 2, .string(SID)]])
    #expect(Procs.agents(second, JOBS, at: T0 + 400000, sessions: [session()])[0]["idleLeft"].array == [])
    let shortRows = rows(500).map { r -> JSON in
      var x = r
      if r["pid"] == 7102 { x["cpuS"] = 1.3 }
      return x
    }
    let short = try Idle.idleRows(db, shortRows, T0 + 500000, defaults, look: look)
    let b = Procs.agents(short, JOBS, at: T0 + 500000, sessions: [session()], idleLimit: Idle.limitFn(defaults, types))[0]
    #expect(b["idleLeft"].array.map { $0["pid"] } == [7601])
    let text = Idle.idleText([a], defaults["queue"]).joined(separator: "\n")
    #expect(rx("^ {2}upload-symbols \\(pid 7102\\) {2}idle 6m40s, \"Main\"; to stop it: kill 7102$", "m").test(text))
    #expect(rx("no CPU used for 3x their type's usual time, at least 5m00s").test(text))
    #expect(Array(Idle.idleText([], defaults["queue"]).dropFirst()) == ["  none"])
  }

  @Test("idle: a reading marks idle agent processes and tells the owning session") func readingTells() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = dir + "/s"
    try mkdirp(state + "/sessions")
    try writeText(state + "/sessions/" + SID, "7000\t/x/\(SID).jsonl\t/Users/x/Project\n")
    let procs: JSON = [
      ["pid": 7000, "ppid": 1, "ageS": 5000, "cpuS": 30, "pcpu": 0, "rssMB": 20, "name": "claude"],
      ["pid": 7600, "ppid": 7000, "ageS": 1000, "cpuS": 0, "pcpu": 0, "rssMB": 2, "name": "zsh"],
      ["pid": 7601, "ppid": 7600, "ageS": 1000, "cpuS": 0, "pcpu": 0, "rssMB": 2, "name": "git"],
    ]
    let fake: JSON = ["readings": [
      "memory": ["totalBytes": 17179869184, "freePercent": 60, "availableMB": 9830, "pressureLevel": 1, "swapUsedMB": 0, "swapTotalMB": 0],
      "cpu": ["cores": 8, "load": [1, 1, 1], "perCore": 0.12], "disk": ["freeGB": 200, "totalBytes": 500000000000, "freeBytes": 200000000000, "usedPercent": 60],
      "agentProcs": procs,
    ]]
    try writeText(dir + "/fake.json", fake.stringify())
    let db = try Store.open(state)
    defer { db.close() }
    let t1 = nowMs()
    let r = try Store.reading(db, defaults, fresh: true, env: ["HEADROOM_FAKE_READING": dir + "/fake.json", "HEADROOM_STATE": state])
    #expect(byPid(r["readings"]["agentProcs"].array)[7601]?["idleS"] == 1000)
    #expect(try Store.latest(db)["readings"]["agentProcs"].array.contains { $0["pid"] == 7601 && $0["idleS"] == 1000 })
    #expect(readText(state + "/tell/" + SID) == "headroom: your leftover git (pid 7601) idle 16m40s; stop it if it's yours\n")
    var later = fake
    let aged = jsRound((nowMs() - t1) / 1000)
    later["readings"]["agentProcs"] = .array(procs.array.map { p in var x = p; x["ageS"] = .number(p["ageS"].jsNum + aged); return x })
    try writeText(dir + "/fake.json", later.stringify())
    _ = try Store.reading(db, defaults, fresh: true, env: ["HEADROOM_FAKE_READING": dir + "/fake.json", "HEADROOM_STATE": state])
    #expect(readText(state + "/tell/" + SID) == "headroom: your leftover git (pid 7601) idle 16m40s; stop it if it's yours\n")
  }

  @Test("idle: a reused pid starts over; cputime 0 counts from the process start") func reused() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir + "/b")
    defer { db.close() }
    _ = try Idle.track(db, [["pid": 1, "ageS": 100, "cpuS": 0.5, "name": "x"], ["pid": 2, "ageS": 50, "cpuS": 0, "name": "y"]], T0)
    let m = try Idle.track(db, [["pid": 1, "ageS": 10, "cpuS": 0.5, "name": "x"], ["pid": 2, "ageS": 150, "cpuS": 0, "name": "y"]], T0 + 100000)
    #expect([m[1]!.idleS, m[2]!.idleS] == [0, 150])
    #expect(Idle.parseListen("p12\nf3\np40\n") == [12, 40])
  }

  @Test("idle: processes started as daemons are never leftovers") func daemons() {
    #expect(Idle.isDaemon(9_000_001, args: { _ in "/usr/bin/git -c core.fsmonitor= fsmonitor--daemon run" }))
    #expect(!Idle.isDaemon(9_000_002, args: { _ in "/usr/bin/tail -f out.log" }))
    #expect(!Idle.isDaemon(9_000_003, args: { _ in nil }))
  }

  @Test("idle: limit is overdueFactor x the type's usual minutes, floored at overdueMinSeconds") func limit() {
    let q = defaults["queue"]
    #expect(Idle.idleLimit("upload-symbols", "P", types: types, queue: q) == max(q["overdueMinSeconds"].jsNum, q["overdueFactor"].jsNum * 2 * 60))
    #expect(Idle.idleLimit("upload-symbols", "P", types: types, queue: q) == 360)
    #expect(Idle.idleLimit("xcodebuild", "P", types: types, queue: q) == 1800)
    func measured(_ m: Double) -> JSON { ["other/P": ["source": "measured", "minutes": .number(m * 1.5), "usualMinutes": .number(m)]] }
    #expect(Idle.idleLimit("git", "P", estimates: measured(10), types: types, queue: q) == 1800)
    #expect(Idle.idleLimit("git", "P", estimates: measured(0.5), types: types, queue: q) == 300)
  }

  @Test("idle: the owning session is told once per process, through pretool.sh, as context and never as a deny") func told() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = dir + "/c"
    let db = try Store.open(state)
    let look: ([Double]) -> Set<Double>? = { _ in [7301] }
    _ = try Idle.idleRows(db, rows(0), T0, defaults, look: look)
    let second = try Idle.idleRows(db, rows(400), T0 + 400000, defaults, look: look)
    let ctx = Idle.TellCtx(rows: second, jobs: JOBS, sessions: { [session()] }, estimates: { .null }, types: types, limits: defaults, at: T0 + 400000, dir: state)
    let told = try Idle.tellIdle(db, ctx)
    #expect(told.map { $0["line"].jsText } == [
      "headroom: your leftover upload-symbols (pid 7102) idle 6m40s; stop it if it's yours",
      "headroom: your leftover git (pid 7601) idle 6m40s; stop it if it's yours",
    ])
    var later = ctx
    later.at = T0 + 401000
    #expect(try Idle.tellIdle(db, later) == [])
    var drift = ctx
    drift.at = T0 + 404000
    drift.rows = second.map { r in var r = r; r["start"] = .null; return r }
    #expect(try Idle.tellIdle(db, drift) == [])
    db.close()
    let file = state + "/tell/" + SID
    let lines = readText(file) ?? ""
    let env = ["HEADROOM_STATE": state, "HEADROOM_BIN": binary, "HEADROOM_CLAUDE_PROJECTS": dir + "/projects"]
    func hook(_ command: String) throws -> Out {
      let input: JSON = ["session_id": .string(SID), "cwd": .string(dir), "tool_name": "Bash", "tool_input": ["command": .string(command)]]
      return try spawn("/bin/sh", [PRETOOL], input.stringify(), env)
    }
    let r = try hook("ls -la")
    #expect(r.code == 0)
    #expect(try JSON.parse(r.stdout)["hookSpecificOutput"] == ["hookEventName": "PreToolUse", "additionalContext": .string(lines.jsTrim)])
    #expect(!FileManager.default.fileExists(atPath: file))
    #expect(try hook("ls -la").stdout == "")
    try writeText(file, Idle.tellLine(["name": "up\"load", "pid": 5, "idleS": 10680]) + "\n")
    let deny = try JSON.parse(try hook("cargo build").stdout)["hookSpecificOutput"]
    #expect(deny["permissionDecision"] == "deny")
    #expect(deny["permissionDecisionReason"].jsText.contains("headroom: your leftover up?load (pid 5) idle 2h58m; stop it if it's yours"))
    #expect(!(try hook("cargo build").stdout.contains("leftover")))
  }

  @Test("cutoff: one line when the forecast passes the timeout of a foreground command") func cutoff() {
    let e: JSON = ["source": "measured", "usualMinutes": 4, "minutes": 6, "factor": 1.5]
    let env = ["HEADROOM_CLAUDE_PROJECTS": "/home/p"]
    func ev(_ input: JSON, _ transcript: String? = nil) -> JSON {
      var t: JSON = ["command": "npm test"]
      for (k, v) in input.entries { t[k] = v }
      var o: JSON = ["tool_input": t]
      if let transcript { o["transcript_path"] = .string(transcript) }
      return o
    }
    func with(_ e: JSON, _ patch: JSON) -> JSON {
      var x = e
      for (k, v) in patch.entries { x[k] = v }
      return x
    }
    #expect(Hook.cutoffLine(e, Hook.timeoutOf(ev(["timeout": 300000]), env)) == "headroom: usually 4m00s, about 6m00s at current load; your timeout is 5m00s: use run_in_background or a longer timeout")
    #expect(Hook.cutoffLine(with(e, ["factor": 1, "minutes": 4]), Hook.timeoutOf(ev(["timeout": 180000]), env)) == "headroom: usually 4m00s; your timeout is 3m00s: use run_in_background or a longer timeout")
    #expect(Hook.timeoutOf(ev(.emptyObject, "/home/p/x/s.jsonl"), env) == 120)
    #expect(Hook.timeoutOf(ev(.emptyObject, "/home/p/x/s.jsonl"), env.merging(["BASH_DEFAULT_TIMEOUT_MS": "600000"]) { $1 }) == 600)
    #expect(Hook.cutoffLine(e, Hook.timeoutOf(ev(.emptyObject, "/home/p/x/s.jsonl"), env)) == "headroom: usually 4m00s, about 6m00s at current load; your timeout is 2m00s: use run_in_background or a longer timeout")
    #expect(Hook.timeoutOf(ev(.emptyObject, "/home/u/.codex/sessions/s.jsonl"), env) == nil)
    #expect(Hook.timeoutOf(ev(.emptyObject), env) == nil)
    #expect(Hook.cutoffLine(e, Hook.timeoutOf(ev(["timeout": 300000, "run_in_background": true]), env)) == nil)
    #expect(Hook.cutoffLine(with(e, ["usualMinutes": 1]), Hook.timeoutOf(ev(["timeout": 300000]), env)) == nil)
    #expect(Hook.innerTimeout("timeout 300 nice -n 19 npm run test:changed") == 300)
    #expect(Hook.innerTimeout("cd x && timeout -k 5 2m npm test") == 120)
    #expect(Hook.innerTimeout("nice -n 19 gtimeout 1h cargo test") == 3600)
    #expect(Hook.innerTimeout("echo timeout 5") == nil)
    #expect(Hook.innerTimeout("npm test") == nil)
    #expect(Hook.timeoutOf(ev(["command": "timeout 300 npm test", "timeout": 600000]), env) == 300)
    #expect(Hook.timeoutOf(ev(["command": "timeout 300 npm test", "run_in_background": true]), env) == 300)
    #expect(Hook.cutoffLine(e, Hook.timeoutOf(ev(["command": "timeout 300 npm test"]), env)) == "headroom: usually 4m00s, about 6m00s at current load; your timeout is 5m00s: use run_in_background or a longer timeout")
    #expect(Hook.cutoffLine(with(e, ["source": "guess"]), Hook.timeoutOf(ev(["timeout": 60000]), env)) == nil)
  }

  @Test("cutoff: headroom hook adds it to a headroom run line, to a deny, and leaves fast or background jobs alone") func cutoffHook() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    try FileManager.default.createDirectory(atPath: dir + "/proj", withIntermediateDirectories: true)
    let state = dir + "/d"
    let db = try Store.open(state)
    let known = Hook.key(Hook.dirOf(dir + "/proj"), "npm test")
    for _ in 0..<2 { try Store.record(db, ["type": "test-suite", "project": "proj", "cmd_key": JSON(known)], ["status": "done", "durationS": 240, "peakMB": 100, "cpuS": 200, "exitCode": 0, "loadAvg": 1]) }
    for _ in 0..<2 { try Store.record(db, ["type": "test-file", "project": "proj"], ["status": "done", "durationS": 5, "peakMB": 100, "cpuS": 5, "exitCode": 0, "loadAvg": 1]) }
    db.close()
    try FileManager.default.createDirectory(atPath: dir + "/proj", withIntermediateDirectories: true)
    let env = ["HEADROOM_STATE": state, "HEADROOM_CLAUDE_PROJECTS": dir + "/projects", "HEADROOM_TMP_ROOT": dir + "/gtmp"]
    func hook(_ toolInput: JSON) throws -> JSON {
      let input: JSON = ["session_id": "s1", "cwd": .string(dir), "tool_name": "Bash", "tool_input": toolInput]
      let r = try spawn(binary, ["hook"], input.stringify(), env)
      return r.stdout.isEmpty ? .null : try JSON.parse(r.stdout)["hookSpecificOutput"]
    }
    let line = rx("^headroom: usually 4m00s(, about \\S+ at current load)?; your timeout is 3m00s: use run_in_background or a longer timeout$")
    let runLine = "cd proj && node \"/x/headroom.mjs\" run -- npm test"
    let run = try hook(["command": .string(runLine), "timeout": 180000])
    #expect(run["permissionDecision"].isNull)
    #expect(line.test(run["additionalContext"].jsText))
    let deny = try hook(["command": "cd proj && npm test", "timeout": 180000])
    #expect(deny["permissionDecision"] == "deny")
    #expect(deny["permissionDecisionReason"].jsText.components(separatedBy: "\n").contains { line.test($0) })
    #expect(!rx("your timeout").test(try hook(["command": "cd proj && npm test", "timeout": 180000, "run_in_background": true])["permissionDecisionReason"].jsText))
    #expect(try hook(["command": .string(runLine), "timeout": 180000, "run_in_background": true]) == .null)
    #expect(try hook(["command": .string(runLine)]) == .null)
    #expect(try hook(["command": "cd proj && node --test a.test.js", "timeout": 60000]) == .null)
  }
}
