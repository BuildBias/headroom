import Foundation
import Testing
@testable import HeadroomCore

fileprivate func re(_ source: String, _ flags: String = "") -> JSRegExp { try! JSRegExp(source, flags) }

fileprivate let ROOT = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
fileprivate let PRETOOL = ROOT + "/hooks/pretool.sh"
fileprivate let SID = "0b6f1c2e-1234-4cde-9abc-1234567890ab"

fileprivate func tmp() throws -> String {
  let d = NSTemporaryDirectory() + "headroom-now-" + UUID().uuidString
  try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
  return d
}

fileprivate func fresh(_ dir: String, _ name: String) throws -> String {
  let p = dir + "/" + name
  try FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
  return p
}

fileprivate func put(_ p: String, _ text: String) throws { try Data(text.utf8).write(to: URL(fileURLWithPath: p)) }
fileprivate func ls(_ p: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: p)) ?? []).sorted() }

fileprivate func setMtime(_ p: String, _ s: Double) {
  let sec = s.rounded(.down)
  let tv = timeval(tv_sec: Int(sec), tv_usec: Int32((s - sec) * 1e6))
  var both = [tv, tv]
  utimes(p, &both)
}

fileprivate struct ShOut { var status: Int32; var stdout: String; var stderr: String }

fileprivate func hook(_ input: String, _ state: String, _ extra: [String: String] = [:]) throws -> ShOut {
  let p = Process()
  p.executableURL = URL(fileURLWithPath: "/bin/sh")
  p.arguments = [PRETOOL]
  var env = ProcessInfo.processInfo.environment
  env["HEADROOM_STATE"] = state
  env["HEADROOM_NODE"] = ""
  env["HEADROOM_BIN"] = builtBinary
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

fileprivate func INPUT(_ command: String, _ description: String?, _ sid: String = SID) -> String {
  var input: JSON = ["command": .string(command)]
  if let description { input["description"] = .string(description) }
  return ([
    "session_id": .string(sid), "transcript_path": "/x/t.jsonl", "cwd": "/tmp", "permission_mode": "default", "hook_event_name": "PreToolUse", "tool_name": "Bash",
    "tool_input": input, "tool_use_id": "toolu_1",
  ] as JSON).stringify()
}

fileprivate func lines(_ state: String, _ sid: String = SID) -> [String] {
  (readText(state + "/now/" + sid) ?? "").jsSplit("\n").filter { !$0.isEmpty }
}

fileprivate func ok(_ r: ShOut) -> Bool { r.status == 0 && r.stdout == "" && r.stderr == "" }

@Suite struct NowTests {
  @Test("pretool.sh records time, agent pid and description of a plain command, and nothing of the command")
  func plain() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = try fresh(dir, "plain")
    let t0 = (Date().timeIntervalSince1970).rounded(.down)
    let r = try hook(INPUT("ls -la SECRET_PATH_X", "List files"), state)
    let t1 = (Date().timeIntervalSince1970).rounded(.down)
    #expect(ok(r))
    let all = lines(state)
    #expect(all.count == 1)
    let line = all[0]
    let m = re("^(\\d+) (\\d+) List files\\t: =toolu_1 - 0 ([0-9.]+)$").exec(line)
    #expect(m != nil, "\(line)")
    let t = Double(m?[1] ?? "") ?? 0, pid = Double(m?[2] ?? "") ?? 0
    #expect(t >= t0 && t <= t1, "\(line)")
    #expect(pid == Double(getpid()))
    #expect(JSON(Now.parseNames(line + "\n")) == [["t": .number(t), "ppid": .number(Double(getpid())), "name": "List files", "i": 0, "u": "toolu_1", "agentId": nil, "bg": false, "print": .string(Shell.print("ls -la SECRET_PATH_X"))]])
    #expect(!re("SECRET|ls -la").test(readText(state + "/now/" + SID) ?? ""))
    #expect(try hook(INPUT("cat x", nil), state).status == 0)
    #expect(re("^\\d+ \\d+ \\t: =toolu_1 - 0 [0-9.]+$").test(lines(state).last ?? ""))
    #expect(Now.parseNames(lines(state).last).first?["name"].isNull == true)
  }

  @Test("pretool.sh keeps nasty descriptions on one line, cut, and they decode back")
  func nasty() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = try fresh(dir, "nasty")
    let text = "Say \"hi\" \\ back\\slash\nnew line\ttab é中😀 " + String(repeating: "x", count: 300)
    let plain = INPUT("ls", text)
    let escaped = plain.replacingFirst("é", "\\u00e9").replacingFirst("中", "\\u4e2d")
    let inputs = [plain, escaped, INPUT("echo ,\"description\":\"fake\"", "Real one"), (["session_id": .string(SID), "tool_input": ["description": "First \"key\"", "command": "x"]] as JSON).stringify()]
    for input in inputs { #expect(try hook(input, state).status == 0) }
    let raw = lines(state)
    #expect(raw.count == 4)
    for l in raw {
      let body = re("\\t: =\\S+ \\S+ [01](?: [0-9.]+)?$").replace(l, "")
      #expect(!re("[\\x00-\\x1f\\x7f]").test(body))
      #expect(re("\\t: =\\S+ \\S+ [01](?: [0-9.]+)?$").replace(re("^\\d+ \\d+ ").replace(l, ""), "").unicodeScalars.count <= 80, "\(l)")
    }
    let names = Now.readNames(state + "/now").map { $0["name"].jsText }
    #expect(re("^Say \"hi\" \\\\ back\\\\slash new line tab é中😀 x+$").test(names[0]))
    #expect(re("^Say \"hi\" \\\\ back\\\\slash new line tab é中😀 x+$").test(names[1]))
    #expect(names[1].unicodeScalars.count < names[0].unicodeScalars.count)
    #expect(Array(names[2...]) == ["Real one", "First \"key\""])
    #expect(Now.decode("a\\\"b\\\\c\\u00e9\\u00") == "a\"b\\cé")
    #expect(Now.decode("ends with \\") == "ends with ")
    #expect(Now.nameOf(String(repeating: "y", count: 100)) == String(repeating: "y", count: 79) + "…")
    #expect(Now.nameOf("  ") == nil)
  }

  @Test("pretool.sh trims its file to the last 100 lines once it passes 16 KB")
  func trim() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = try fresh(dir, "trim")
    for i in 0..<200 { _ = try hook(INPUT("ls", "Call number \(i) " + String(repeating: "y", count: 60)), state) }
    let all = lines(state)
    let size = (try? FileManager.default.attributesOfItem(atPath: state + "/now/" + SID)[.size] as? Int) ?? 0
    #expect(all.count >= 20 && all.count < 200, "\(all.count) lines")
    #expect(size < 24576, "\(size) bytes")
    #expect(re(" Call number 199 y+\\t: =toolu_1 - 0 [0-9.]+$").test(all.last ?? ""))
    let n = all.map { Int(re("Call number (\\d+)").exec($0)?[1] ?? "") ?? -1 }
    #expect(n == n.indices.map { 200 - n.count + $0 })
  }

  @Test("pretool.sh fails silently: no session, bad session, empty or broken input, state not writable")
  func failsSilently() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = try fresh(dir, "fail")
    let inputs = [
      re("\"session_id\":\"[^\"]*\",").replace(INPUT("ls", "No session"), ""), INPUT("ls", "Bad", "../../etc/x"), INPUT("ls", "Long", String(repeating: "a", count: 65)), "",
      "not json \"session_id\":\"", "{\"session_id\":\"abc\",\"tool_input\":{\"description\":\"unterminated",
    ]
    for input in inputs { #expect(ok(try hook(input, state)), "\(input.jsSlice(0, 40))") }
    #expect(ls(state + "/now") == [])
    let ro = try fresh(dir, "ro")
    chmod(ro, 0o555)
    defer { chmod(ro, 0o755) }
    for input in [INPUT("ls", "List"), INPUT("npm test", "Tests")] { #expect(ok(try hook(input, ro))) }
    let marker = dir + "/marker", fake = dir + "/fake-node.sh"
    try put(fake, "#!/bin/sh\necho x >> \"\(marker)\"\n")
    chmod(fake, 0o755)
    #expect(try hook(INPUT("npm test", "Tests"), ro, ["HEADROOM_NODE": fake]).status == 0)
    #expect(fileExists(marker))
    #expect(ls(ro) == [])
    let missing = try hook(INPUT("ls", "List"), dir + "/nope/state")
    #expect(ok(missing))
  }

  @Test("pairUp: closest in time order, denied lines skipped, same-second commands keep their order")
  func pairUp() {
    func r(_ t: Double, _ i: Int, _ name: String) -> JSON { ["t": .number(t), "i": JSON(i), "name": .string(name)] }
    func get(_ list: [(pid: Double, rec: JSON)], _ pid: Double) -> JSON { list.first { $0.pid == pid }?.rec ?? .null }
    let p = Procs.pairUp([r(100, 0, "A"), r(100, 1, "B")], [["pid": 11, "start": 100.6], ["pid": 10, "start": 100.3]])
    #expect([get(p, 10)["name"], get(p, 11)["name"]] == ["A", "B"])
    let q = Procs.pairUp([r(100, 0, "denied"), r(103, 1, "retry")], [["pid": 20, "start": 103.4]])
    #expect(get(q, 20)["name"] == "retry")
    #expect(Procs.pairUp([r(100, 0, "late")], [["pid": 30, "start": 111]]).count == 0)
    #expect(Procs.pairUp([r(100, 0, "early")], [["pid": 31, "start": 97.9]]).count == 0)
  }

  @Test("a finished background command is not handed to a git watcher or to a process started before it")
  func finishedBackground() {
    let rec: JSON = ["t": 1000, "ppid": 50, "name": "Build", "i": 0, "u": "toolu_1", "agentId": nil, "bg": true, "sid": "s"]
    func row(_ pid: Double, _ ppid: Double, _ name: String, _ age: Double) -> JSON {
      ["pid": .number(pid), "ppid": .number(ppid), "name": .string(name), "ageS": .number(age), "rssMB": 1, "pcpu": 0, "cpuS": 0]
    }
    func commands(_ child: JSON) -> [JSON] {
      Procs.agents([row(50, 1, "claude", 500), child], [], names: [rec], at: 1104000)[0]["commands"].array
    }
    let watcher = Procs.dated(row(60, 50, "sh", 101), 1100, argv: { _ in ["/bin/sh", "-c", "git fsmonitor--daemon run"] })
    #expect(commands(watcher) == [])
    #expect(commands(Procs.dated(row(61, 50, "sh", 105), 1100, argv: { _ in nil })) == [])
    #expect(commands(Procs.dated(row(62, 50, "sh", 99), 1100, argv: { _ in nil })).count == 1)
  }

  static func wrapped(_ command: String) -> [String] {
    ["/bin/zsh", "-c", "source /x/shell-snapshots/s.sh 2>/dev/null || true && setopt X && eval '" + command.replacingOccurrences(of: "'", with: "'\"'\"'") + "' < /dev/null && pwd -P >| /tmp/x"]
  }

  @Test("pretool.sh and the running shell give the same print, whatever the command holds")
  func samePrint() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = try fresh(dir, "print")
    for c in ["ls", "sh run.sh over", "echo \"it's\" 'a' \\n $HOME `x`", "a\n\tb \\\" \",\" \"},\" * ?", "écho 日本 😀 \u{1}", String(repeating: "npm run build -- 12 && ", count: 300), "echo '\"command\":\"x\"'"] {
      for d in ["Same", nil] as [String?] {
        #expect(try hook(INPUT(c, d), state).status == 0)
        let (text, isWrapped) = Shell.command(Self.wrapped(c))
        #expect(text == c && isWrapped)
        #expect(Now.parseNames(lines(state).last).first?["print"].asString == Shell.print(c), "\(c)")
      }
    }
  }

  @Test("agents: commands started together keep their own names, and a finished one never moves to another process")
  func ownNames() {
    func row(_ pid: Double, _ start: Double, _ argv: [String]?) -> JSON {
      Procs.dated(["pid": .number(pid), "ppid": 50, "name": "zsh", "ageS": .number(1100 - start), "rssMB": 1, "pcpu": 0, "cpuS": 0], 1100, argv: { _ in argv })
    }
    func rec(_ i: Int, _ t: Double, _ name: String, _ command: String) -> JSON {
      ["t": .number(t), "ppid": 50, "name": .string(name), "i": JSON(i), "u": .string("toolu_\(i)"), "agentId": nil, "bg": true, "sid": "s", "print": .string(Shell.print(command))]
    }
    let claude: JSON = ["pid": 50, "ppid": 1, "name": "claude", "ageS": 500, "rssMB": 1, "pcpu": 0, "cpuS": 0]
    let recs = [rec(0, 1000, "A", "run a"), rec(1, 1000, "B", "run b"), rec(2, 1000, "C", "run c")]
    func names(_ rows: [JSON]) -> [String] {
      Procs.agents([claude] + rows, [], names: .array(recs), at: 1100000)[0]["commands"].array.map { "\($0["name"].jsText)\($0["mb"].jsText)" }.sorted()
    }
    func sized(_ r: JSON, _ mb: Double) -> JSON { var x = r; x["rssMB"] = .number(mb); return x }
    let a = sized(row(63, 1000, Self.wrapped("run a")), 1), b = sized(row(62, 1001, Self.wrapped("run b")), 2), c = sized(row(61, 1000, Self.wrapped("run c")), 3)
    #expect(names([a, b, c]) == ["A1", "B2", "C3"])
    #expect(names([c]) == ["C3"])
    #expect(names([sized(row(70, 1090, Self.wrapped("run b")), 9)]) == ["B9"])
    #expect(names([row(71, 1003, ["/bin/sh", "-c", "some helper"])]) == [])
    #expect(names([row(72, 1003, ["node", "server.js"])]) == [])
  }

  @Test("agents: a queued command's clock starts when the job starts, with or without a name")
  func clockSkipsTheQueue() {
    func row(_ pid: Double, _ ppid: Double, _ name: String, _ age: Double) -> JSON {
      ["pid": .number(pid), "ppid": .number(ppid), "name": .string(name), "ageS": .number(age), "rssMB": 1, "pcpu": 0, "cpuS": 0]
    }
    let rows = [row(50, 1, "claude", 5000), row(60, 50, "zsh", 1828), row(61, 60, "headroom", 1828), row(62, 61, "gradle", 28)]
    let rec: JSON = ["t": 3172, "ppid": 50, "name": "Build", "i": 0, "u": "toolu_1", "agentId": nil, "bg": true, "sid": "s"]
    func agent(_ names: [JSON], _ started: JSON) -> JSON {
      Procs.agents(rows, [["id": 7, "pid": 61, "childPid": 62, "type": "jvm-build", "state": "running", "startedAt": started]], names: .array(names), at: 5000000)[0]
    }
    #expect(agent([rec], 4972000)["commands"].array.map { $0["ageS"] } == [28])
    #expect(agent([rec], nil)["commands"].array.map { $0["ageS"] } == [1828])
    #expect(agent([], 4972000)["groups"].array.first { $0["headroom"].truthy }?["oldestS"] == 28)
  }

  @Test("agents: names live commands by start time, keeps Headroom jobs once, leaves unnamed processes as groups")
  func agentsNamed() {
    let rows = Procs.parseProcs(Cases.NAMED_PS)
    let names = Now.parseNames(Cases.NAMED_LINES)
    let all = Procs.agents(rows, Cases.NAMED_JOBS, names: JSON(names), at: Cases.NAMED_AT)
    let a = all[0], b = all[1]
    #expect(a["pid"] == 4000)
    let turn = Now.nameOf("Turn load-test staging off and check that it \\\"really\\\" stopped, then report back to me")!
    #expect(turn.hasSuffix("…") && turn.unicodeScalars.count == 80)
    #expect(a["commands"] == [
      ["name": "Watch the build log", "ageS": 120, "count": 2, "mb": 12, "cpu": 5, "procs": [["name": "zsh", "count": 1], ["name": "tail", "count": 1]], "headroom": nil, "agentId": nil, "loop": false],
      ["name": "Run the tests through Headroom", "ageS": 60, "count": 3, "mb": 342, "cpu": 91, "procs": [["name": "zsh", "count": 1], ["name": "node", "count": 1], ["name": "npm", "count": 1]], "headroom": ["jobId": 9, "type": "test-suite", "label": "Run the tests", "state": "running"], "agentId": nil, "loop": false],
      ["name": .string(turn), "ageS": 35, "count": 3, "mb": 43, "cpu": 12, "procs": [["name": "zsh", "count": 1], ["name": "node", "count": 1], ["name": "sleep", "count": 1]], "headroom": nil, "agentId": nil, "loop": false],
    ])
    #expect(a["groups"] == [
      ["name": "python3", "count": 1, "mb": 50, "cpu": 0, "oldestS": 3600],
      ["name": "zsh", "count": 1, "mb": 2, "cpu": 0, "oldestS": 3600],
    ])
    #expect([a["loops"]["count"], a["totals"]["procs"]] == [0, 10])
    #expect([b["pid"], b["commands"], .array(b["groups"].array.map { $0["name"] })] == [6000, [], ["zsh"]])
    var d = Procs.leftovers(rows)
    d["agents"] = [a, b]
    let text = Procs.procsText(d)
    #expect(re("^ {4}\"Watch the build log\" {2}not through Headroom {2}running 2m, 12 MB, 5% CPU \\(zsh tail\\)$", "m").test(text))
    #expect(re("^ {4}\"Run the tests through Headroom\" {2}headroom: test-suite \\(job 9, running\\) {2}running 1m, 342 MB, 91% CPU \\(zsh node npm\\)$", "m").test(text))
    #expect(!re("Old thing|List the folder|From a session that ended|headroom: test-suite \"Run the tests\"").test(text))
    let gone = rows.filter { ![4200, 4201, 4202].contains($0["pid"].jsNum) }
    let after = Procs.agents(gone, Cases.NAMED_JOBS, names: JSON(names), at: Cases.NAMED_AT).first { $0["pid"] == 4000 } ?? .null
    #expect(after["commands"].array.map { $0["name"].jsText } == ["Watch the build log", "Run the tests through Headroom"])
    #expect(Procs.agents(rows, Cases.NAMED_JOBS).first { $0["pid"] == 4000 }?["commands"] == [])
    let later = Procs.agents(rows, Cases.NAMED_JOBS, names: JSON(names), at: Cases.NAMED_AT + 3600000).first { $0["pid"] == 4000 } ?? .null
    #expect(later["commands"] == [])
  }

  @Test("agents: a line whose agent process is gone names a process only when exactly one fits")
  func agentsGone() {
    let T = Cases.NAMED_AT / 1000
    let ps = """
      PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM
     4000     1  4000    05:00:00   1:00.00   2.0 204800 claude
     4100  4000  4100       00:20   0:00.10   0.0   2048 zsh
     4500  4000  4500       00:50   0:00.10   0.0   2048 zsh
     4600  4000  4600       00:51   0:00.10   0.0   2048 zsh

    """
    let one = Procs.agents(Procs.parseProcs(ps), [], names: JSON(Now.parseNames("\((T - 21).js) 9999 Lone one\t:\n")), at: Cases.NAMED_AT)[0]
    #expect(one["commands"].array.map { $0["name"].jsText } == ["Lone one"])
    let two = Procs.agents(Procs.parseProcs(ps), [], names: JSON(Now.parseNames("\((T - 51).js) 9999 Which one\t:\n")), at: Cases.NAMED_AT)[0]
    #expect(two["commands"] == [])
  }

  @Test("pruneNames removes files older than a day whose agent process is gone")
  func pruneNames() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let now = try fresh(dir, "prune") + "/now"
    try FileManager.default.createDirectory(atPath: now, withIntermediateDirectories: true)
    let old = (nowMs() - 2 * 86400000) / 1000
    try put(now + "/gone-old", "1 111 a\t:\n")
    try put(now + "/live-old", "1 222 b\t:\n")
    try put(now + "/gone-new", "1 111 c\t:\n")
    try put(now + "/not.a.session", "1 111 d\t:\n")
    for f in ["gone-old", "live-old", "not.a.session"] { setMtime(now + "/" + f, old) }
    #expect(Now.pruneNames(now, { $0 == 222 }) == 1)
    #expect(ls(now) == ["gone-new", "live-old", "not.a.session"])
    #expect(Now.pruneNames(dir + "/missing", { _ in false }) == 0)
  }
}

fileprivate extension String {
  func replacingFirst(_ a: String, _ b: String) -> String {
    guard let r = range(of: a) else { return self }
    return replacingCharacters(in: r, with: b)
  }
}
