import Foundation
import Testing
@testable import HeadroomCore

fileprivate func re(_ source: String, _ flags: String = "") -> JSRegExp { try! JSRegExp(source, flags) }

fileprivate let SID = "5e5510aa-1234-4cde-9abc-1234567890ab"
fileprivate let ID = "a1b2c3d4e5f6a7b8c"

fileprivate func tmp() throws -> String {
  let d = NSTemporaryDirectory() + "headroom-subwork-" + UUID().uuidString
  try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
  return d
}

fileprivate func put(_ p: String, _ text: String) throws { try Data(text.utf8).write(to: URL(fileURLWithPath: p)) }
fileprivate func append(_ p: String, _ text: String) throws {
  let h = try FileHandle(forWritingTo: URL(fileURLWithPath: p))
  defer { try? h.close() }
  try h.seekToEnd()
  try h.write(contentsOf: Data(text.utf8))
}
fileprivate func fileSize(_ p: String) -> Double { Double((try? FileManager.default.attributesOfItem(atPath: p)[.size] as? Int) ?? -1) }
fileprivate func mkdir(_ p: String) throws { try FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true) }

fileprivate func setMtime(_ p: String, _ s: Double) {
  let sec = s.rounded(.down)
  let tv = timeval(tv_sec: Int(sec), tv_usec: Int32((s - sec) * 1e6))
  var both = [tv, tv]
  utimes(p, &both)
}

fileprivate func j(_ o: JSON) -> String { o.stringify() + "\n" }
fileprivate func user(_ content: JSON) -> String { j(["type": "user", "message": ["role": "user", "content": content], "timestamp": "2026-12-10T10:00:00.000Z"]) }
fileprivate func meta(_ content: JSON) -> String { j(["type": "user", "isMeta": true, "message": ["role": "user", "content": content]]) }
fileprivate func said(_ content: JSON) -> String { j(["type": "assistant", "message": ["role": "assistant", "content": content], "timestamp": "2026-12-10T10:00:01.000Z"]) }
fileprivate func text(_ t: String) -> JSON { ["type": "text", "text": .string(t)] }

fileprivate struct Setup {
  let state: String, root: String, folder: String
  func file(_ id: String) -> String { folder + "/subagents/agent-\(id).jsonl" }
}

fileprivate func setup(_ dir: String, _ name: String) throws -> Setup {
  let state = dir + "/" + name + "/state", root = dir + "/" + name + "/projects"
  let folder = root + "/-Users-x-Proj/" + SID
  try mkdir(folder + "/subagents")
  for d in ["now", "events", "sessions"] { try mkdir(state + "/" + d) }
  try put(state + "/sessions/" + SID, "4000\t\(folder).jsonl\t/Users/me/Proj\n")
  return Setup(state: state, root: root, folder: folder)
}

fileprivate func first() -> String {
  user("Find the slow query.\n\nLook in db.js only.") + meta("<system-reminder>ignored</system-reminder>")
    + said([["type": "thinking", "thinking": "SECRET_THINKING"], text("Now the live evidence."), ["type": "tool_use", "id": "t1", "name": "Bash", "input": ["command": "SECRET_CMD"]]])
    + user([["type": "tool_result", "tool_use_id": "t1", "content": "SECRET_OUTPUT"]]) + "not json at all\n" + j([1, 2]) + j(["type": "assistant", "message": "odd"])
    + said("A string reply.\n\nWith   two paragraphs.")
}

@Suite struct SubworkTests {
  @Test("readWork: brief, narration only, a partial last line, then only the appended tail, then a replaced file")
  func readWork() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let s = try setup(dir, "read")
    let f = s.file(ID)
    try put(f, first() + "{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"half")
    let a = Subwork.readWork(f)
    #expect(a["brief"] == "Find the slow query.\n\nLook in db.js only.")
    #expect(a["notes"] == ["Now the live evidence.", "A string reply. With two paragraphs."])
    #expect(a["report"] == "A string reply.\n\nWith   two paragraphs.")
    #expect(a["offset"].jsNum == Double(first().utf8.count))
    #expect(a["done"] == false)
    #expect(!re("SECRET|half").test(a.stringify()))
    try append(f, " done\"}]}}\n" + said([text("Second note.")]) + said([text("Here is the report."), ["type": "tool_use", "name": "SubagentHandback", "input": ["message": "Final report:\n- one\n- two"]]]))
    let b = Subwork.readWork(f, a)
    #expect(b["read"].jsNum == fileSize(f) - a["offset"].jsNum)
    #expect(b["notes"] == ["Now the live evidence.", "A string reply. With two paragraphs.", "half done", "Second note.", "Here is the report."])
    #expect(b["report"] == "Final report:\n- one\n- two")
    #expect(b["done"] == true)
    #expect(b["offset"].jsNum == fileSize(f))
    let c = Subwork.readWork(f, b)
    #expect([c["read"], c["notes"]["length"], c["report"]] == [0, 5, b["report"]])
    let tmpFile = f + ".new"
    try put(tmpFile, user([text("A new brief")]) + said([text("Fresh start.")]))
    rename(tmpFile, f)
    let d = Subwork.readWork(f, b)
    #expect([d["brief"], d["notes"], d["report"], d["done"]] == ["A new brief", ["Fresh start."], "Fresh start.", false])
    try put(f, user("Shrunk"))
    let e = Subwork.readWork(f, d)
    #expect([e["brief"], e["notes"]] == ["Shrunk", []])
  }

  @Test("readWork: cut lengths, last 30 notes, and a big file read only at its tail the first time")
  func cutLengths() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let f = try setup(dir, "cut").file(ID)
    var lines = [user(.string(String(repeating: "b", count: Subwork.BRIEF_MAX + 500)))]
    for i in 0..<40 { lines.append(said([text("note \(i) " + String(repeating: "n", count: Subwork.NOTE_MAX))])) }
    lines.append(said([text(String(repeating: "r", count: Subwork.REPORT_MAX + 50))]))
    try put(f, lines.joined())
    let a = Subwork.readWork(f)
    #expect(a["brief"].jsText.unicodeScalars.count == Subwork.BRIEF_MAX)
    #expect(a["brief"].jsText.hasSuffix("…"))
    #expect(a["notes"].array.count == Subwork.NOTES_KEEP)
    #expect(a["notes"].array.allSatisfy { $0.jsText.unicodeScalars.count <= Subwork.NOTE_MAX })
    #expect(re("^note 11 ").test(a["notes"][0].jsText))
    #expect(a["report"].jsText.unicodeScalars.count == Subwork.REPORT_MAX)
    let big = try setup(dir, "big").file(ID)
    let pad = said([["type": "tool_use", "name": "Read", "input": ["x": .string(String(repeating: "p", count: 1000))]]])
    let n = Int((Double(Subwork.FIRST_TAIL) * 1.5 / Double(pad.utf8.count)).rounded(.up))
    try put(big, user("Big brief") + said([text("early note")]) + String(repeating: pad, count: n) + said([text("late note")]))
    let b = Subwork.readWork(big)
    #expect([b["brief"], b["notes"], .bool(b["read"].jsNum <= Double(Subwork.FIRST_TAIL)), b["offset"]] == ["Big brief", ["late note"], true, .number(fileSize(big))])
  }

  @Test("refreshSubwork: stores per subagent, skips unchanged files, ends on SubagentStop or quiet, keeps 200 rows")
  func refresh() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let s = try setup(dir, "store")
    let now = nowMs()
    try put(s.file(ID), first())
    try put(s.folder + "/subagents/agent-\(ID).meta.json", (["description": "Slow query", "agentType": "Explore", "model": "opus", "effort": "medium"] as JSON).stringify())
    try put(s.file("b2b2b2b2b2"), user("Other brief") + said([text("Working on it.")]))
    try put(s.file("Bad_Id"), user("x"))
    let old = (now - 700000) / 1000
    try put(s.file("c3c3c3c3c3"), user("Quiet brief") + said([text("Gone quiet.")]))
    setMtime(s.file("c3c3c3c3c3"), old)
    let sec = (now / 1000).rounded(.down)
    try put(s.state + "/events/" + SID, "\((sec - 5).js) 4000 SubagentStart\t: a=\(ID) t=Explore\n\((sec - 1).js) 4000 SubagentStop\t: a=\(ID) t=Explore\n\((sec - 1).js) 4000 SubagentStop\t: a=c3c3c3c3c3\n")
    let db = try Store.open(s.state)
    defer { db.close() }
    let live = { (p: Double) in p == 4000 }
    #expect(try Subwork.refreshSubwork(db, live: live, now: now, root: s.root) == 3)
    var w = try Subwork.subwork(db, .string(ID))
    w["notes"] = w["notes"]["length"]
    #expect(w == [
      "description": "Slow query", "agentType": "Explore", "model": "opus", "effort": "medium", "brief": "Find the slow query.\n\nLook in db.js only.", "notes": 2,
      "report": "A string reply.\n\nWith   two paragraphs.", "startedAt": .number((sec - 5) * 1000), "endedAt": .number((sec - 1) * 1000),
    ])
    let o = try Subwork.subwork(db, "b2b2b2b2b2")
    #expect([o["brief"], o["notes"], o["report"], o["endedAt"]] == ["Other brief", ["Working on it."], nil, nil])
    #expect(try Subwork.subwork(db, "c3c3c3c3c3")["report"] == "Gone quiet.")
    #expect(try Subwork.subwork(db, "zzzzzzzzzz").isNull)
    #expect(try Subwork.subwork(db, "Bad_Id").isNull)
    #expect(try Subwork.refreshSubwork(db, live: live, now: now + 1000, root: s.root) == 0)
    #expect(try Subwork.refreshSubwork(db, live: live, now: now + 5000, root: s.root) == 0)
    try append(s.file("b2b2b2b2b2"), said([text("Next step.")]))
    let memory = Subwork.Memory()
    #expect(try Subwork.refreshSubwork(db, live: live, now: now + 10000, root: s.root, memory: memory) == 1)
    #expect(try Subwork.refreshSubwork(db, live: live, now: now + 16000, root: s.root, memory: memory) == 0)
    #expect(try Subwork.subwork(db, "b2b2b2b2b2")["notes"] == ["Working on it.", "Next step."])
    let list = Subwork.attachNotes([["subagents": [["id": "b2b2b2b2b2", "commands": []], ["id": "ffffffffff", "commands": []]]]], memory.note)
    #expect(JSON(list[0]["subagents"].array.map { [$0["note"], $0["notesCount"]] as JSON }) == [["Next step.", 2], [nil, 0]])
    var rows: [JSON] = []
    for i in 0..<(Subwork.KEEP_ROWS + 20) {
      rows.append(["id": .string("z\(String(i).padStart(6, "0"))"), "session": .string(SID), "notes": [], "updatedAt": .number(now + 20000 + Double(i)), "checkedAt": .number(now), "offset": 0, "mtime": .number(now + 20000)])
    }
    try Subwork.saveWork(db, rows, now + 30000)
    #expect(try db.prepare("SELECT COUNT(*) AS n FROM subwork").get()?["n"] == JSON(Subwork.KEEP_ROWS))
    #expect(try Subwork.subwork(db, "z000000").isNull)
    #expect(try Subwork.subwork(db, .string(ID)).isNull)
    #expect(try Subwork.subwork(db, .string("z\(String(Subwork.KEEP_ROWS + 19).padStart(6, "0"))")).truthy)
  }

  @Test("procs text shows the latest note under its subagent, cut to 100")
  func procsNote() {
    let a: JSON = [
      "kind": "claude", "pid": 1, "ageS": 60, "mb": 10, "totals": ["procs": 0, "mb": 0, "cpu": 0], "idle": false, "commands": [], "groups": [], "loops": ["count": 0],
      "subagents": [
        ["id": "a1", "description": "Look", "agentType": "Explore", "lastActiveS": 5, "commands": [], "note": .string("Now the live evidence. " + String(repeating: "x", count: 200))],
        ["id": "a2", "description": "Quiet one", "lastActiveS": 5, "commands": [], "note": nil],
      ],
    ]
    let out = Procs.procsText(["summary": "", "spinning": [], "loops": [], "longLived": [], "spinningCount": 0, "loopCount": 0, "agents": [a]])
    let line = out.jsSplit("\n").first { $0.contains("note: ") } ?? ""
    #expect(re("^ {6}note: Now the live evidence\\. x+…$").test(line))
    #expect(line.jsSlice("      note: ".jsLength).unicodeScalars.count == 100)
    #expect(out.jsSplit("\n").filter { $0.contains("note: ") }.count == 1)
  }

  @Test("view: /api/subagent returns one subagent, 404 when unknown, 400 for a bad id, same Host and method rules")
  func view() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let s = try setup(dir, "view")
    try put(s.file(ID), first())
    let db = try Store.open(s.state)
    try Subwork.refreshSubwork(db, live: { $0 == 4000 }, root: s.root)
    db.close()
    let p = Process()
    p.executableURL = URL(fileURLWithPath: binary)
    p.arguments = ["view", "--port", "0"]
    var env = ProcessInfo.processInfo.environment
    for (k, v) in ["HEADROOM_STATE": s.state, "HEADROOM_CLAUDE_PROJECTS": s.root, "HEADROOM_TMP_ROOT": dir + "/gtmp", "HEADROOM_VIEW_IDLE_SECONDS": ""] { env[k] = v }
    p.environment = env
    p.currentDirectoryURL = URL(fileURLWithPath: dir)
    let o = Pipe()
    p.standardOutput = o
    try p.run()
    defer { p.terminate() }
    var out = "", port = 0
    let h = o.fileHandleForReading
    while port == 0 {
      let d = h.availableData
      if d.isEmpty { break }
      out += String(decoding: d, as: UTF8.self)
      if let m = re(":(\\d+)\\/\\n").exec(out) { port = Int(m[1]!)! }
    }
    #expect(port > 0)
    let r = try get(port, "/api/subagent?id=\(ID)")
    #expect(r.status == 200)
    #expect(re("^application\\/json").test(r.headers["content-type"] ?? ""))
    #expect(r.headers["cache-control"] == "no-store")
    #expect(r.headers["content-security-policy"] != nil)
    #expect(try JSON.parse(r.body).keys == ["description", "agentType", "model", "effort", "brief", "notes", "report", "startedAt", "endedAt"])
    #expect(try JSON.parse(r.body)["brief"] == "Find the slow query.\n\nLook in db.js only.")
    #expect(try get(port, "/api/subagent?id=ffffffffffff").status == 404)
    for bad in ["", "ABCDEFGH", "abc", String(repeating: "a", count: 41), "..%2Fx", "\(ID)%00"] { #expect(try get(port, "/api/subagent?id=\(bad)").status == 400, "\(bad)") }
    #expect(try get(port, "/api/subagent").status == 400)
    #expect(try get(port, "/api/subagent?id=\(ID)", host: "evil.example:80").status == 403)
    #expect(try get(port, "/api/subagent?id=\(ID)", method: "POST").status == 405)
  }
}

fileprivate var binary: String { builtBinary }

fileprivate struct Reply { var status: Int; var headers: [String: String]; var body: String }

fileprivate func get(_ port: Int, _ path: String, method: String = "GET", host: String? = nil) throws -> Reply {
  let fd = socket(AF_INET, SOCK_STREAM, 0)
  defer { close(fd) }
  var addr = sockaddr_in()
  addr.sin_family = sa_family_t(AF_INET)
  addr.sin_port = in_port_t(UInt16(port).bigEndian)
  addr.sin_addr.s_addr = inet_addr("127.0.0.1")
  let rc = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
  if rc != 0 { throw JSONError(message: "connect failed") }
  let req = "\(method) \(path) HTTP/1.1\r\nHost: \(host ?? "127.0.0.1:\(port)")\r\nConnection: close\r\nContent-Length: 0\r\n\r\n"
  _ = req.withCString { send(fd, $0, strlen($0), 0) }
  var data = Data()
  var buf = [UInt8](repeating: 0, count: 65536)
  while true {
    let n = recv(fd, &buf, buf.count, 0)
    if n <= 0 { break }
    data.append(contentsOf: buf[0..<n])
  }
  let text = String(decoding: data, as: UTF8.self)
  let parts = text.components(separatedBy: "\r\n\r\n")
  let head = parts[0].components(separatedBy: "\r\n")
  let status = Int(head[0].split(separator: " ")[1]) ?? 0
  var headers: [String: String] = [:]
  for l in head.dropFirst() {
    if let i = l.firstIndex(of: ":") { headers[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) }
  }
  return Reply(status: status, headers: headers, body: parts.dropFirst().joined(separator: "\r\n\r\n"))
}
