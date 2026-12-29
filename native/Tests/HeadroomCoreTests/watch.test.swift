import Foundation
import Testing
@testable import HeadroomCore

fileprivate let SID = "feed0000-1111-4222-8333-444455556666"

fileprivate final class Place {
  let dir = "/tmp/headroom-watch-" + UUID().uuidString.prefix(8), env: [String: String]
  var state: String { dir + "/state" }

  init(notes: Int = 0) throws {
    try mkdirp(dir + "/state/sessions")
    try mkdirp(dir + "/state/now")
    try writeText(dir + "/state/sessions/" + SID, "7000\t/x/\(SID).jsonl\t/x/Shop\n")
    let fake: JSON = ["readings": [
      "memory": ["totalBytes": 17179869184, "freePercent": 60, "availableMB": 9830, "pressureLevel": 1, "swapUsedMB": 0], "cpu": ["cores": 8, "perCore": 0.12], "disk": ["freeGB": 200, "totalBytes": 5e11],
      "battery": ["present": false], "thermal": .emptyObject, "agentProcs": [["pid": 7000, "ppid": 1, "ageS": 5000, "cpuS": 30, "pcpu": 0, "rssMB": 20, "name": "claude"]],
    ]]
    try writeText(dir + "/fake.json", fake.stringify())
    env = ProcessInfo.processInfo.environment.merging(["HEADROOM_STATE": dir + "/state", "HEADROOM_CONFIG": dir + "/none", "HEADROOM_FAKE_READING": dir + "/fake.json", "HEADROOM_CLAUDE_PROJECTS": dir + "/projects"]) { $1 }
    let db = try Store.open(state)
    for n in 0..<notes { try Notes.post(db, text: String(repeating: "n", count: 190) + "\(n)", hours: 1, project: "p", now: nowMs()) }
    db.close()
  }

  deinit {
    if keeper > 0 { kill(keeper, SIGKILL) }
    try? FileManager.default.removeItem(atPath: dir)
  }

  @discardableResult
  func run(_ args: [String]) throws -> String {
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: builtBinary)
    p.arguments = args
    p.environment = env
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    try p.run()
    let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit()
    return text
  }

  var keeper: pid_t { readText(state + "/keeper.lock").flatMap { pid_t($0.jsTrim) } ?? 0 }

  func connect() throws -> Reader { Reader(try Wire.connected(try run(["keep", "--address"]).jsTrim).get()) }
}

fileprivate final class Reader {
  let fd: Int32
  var inbox = Inbox(), isClosed = false
  init(_ fd: Int32) { self.fd = fd }
  deinit { close(fd) }

  func send(_ m: JSON) {
    var x = m
    x["v"] = 2
    let b = Wire.bytes(x)
    #expect(write(fd, b, b.count) == b.count)
  }

  func lines(_ ms: Double, until enough: ([JSON]) -> Bool = { _ in false }) -> [JSON] {
    var out: [JSON] = []
    let end = nowMs() + ms
    while nowMs() < end && !isClosed && !enough(out) {
      var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
      if poll(&p, 1, 20) <= 0 { continue }
      let r = inbox.read(fd)
      out += r.lines
      isClosed = r.closed
    }
    return out
  }

  func first(_ tell: String, _ ms: Double = 15000) -> JSON? { lines(ms) { $0.contains { $0["tell"].asString == tell } }.last { $0["tell"].asString == tell } }
}

@Suite struct WatchTests {
  func begins(_ w: inout Watchers, _ now: Double) -> Bool { w.begin(now) }

  @Test("watchers: at once, then at the pace of who watches, a queue change within 0.25 s, one look at a time") func rhythm() {
    var w = Watchers()
    #expect(w.next == .infinity && !begins(&w, 0))
    w.watch(1, panel: false, 1000)
    #expect(w.next == 1000 && begins(&w, 1000) && w.next == .infinity && !begins(&w, 1001))
    w.end(1000, every: 5000, 1040)
    #expect(w.next == 6000)
    w.changed(2000)
    w.changed(2100)
    #expect(w.next == 2250 && !begins(&w, 2249) && begins(&w, 2250))
    w.changed(2260)
    #expect(w.next == .infinity)
    w.end(2250, every: 5000, 2300)
    #expect(w.next == 2510)
    #expect(begins(&w, 2510))
    w.end(2510, every: 5000, 2520)
    w.watch(2, panel: true, 3000)
    #expect(w.isPanel && w.next == 3000 && begins(&w, 3000))
    w.end(3000, every: 5000, 3050)
    #expect(w.next == 7000)
    w.watch(2, panel: false, 3500)
    #expect(!w.isPanel && w.next == 7000)
    w.leave(1)
    w.leave(2)
    #expect(w.next == .infinity && !begins(&w, 9000))
  }

  @Test("sessions: a file that grows is read from where it ended, an unfinished line again, a new file from its start") func tail() throws {
    let p = try Place(), file = p.state + "/now/" + SID, m = Sessions.Memory(), T = (nowMs() / 1000).rounded(.down)
    func names() -> [String] { Sessions.loadSessions(p.state, root: p.dir, memory: m).first { $0.sid == SID }!.records.map { "\($0["name"]) \($0["line"])" } }
    func fresh() -> [String] { Sessions.loadSessions(p.state, root: p.dir).first { $0.sid == SID }!.records.map { "\($0["name"]) \($0["line"])" } }
    func add(_ s: String) throws { try writeText(file, (readText(file) ?? "") + s, append: s) }
    func writeText(_ f: String, _ whole: String, append s: String) throws {
      let fd = open(f, O_WRONLY | O_CREAT | O_APPEND, 0o600)
      defer { close(fd) }
      #expect(write(fd, s, s.utf8.count) == s.utf8.count)
    }
    try add("\(T.js) 7000 One\t:\n")
    #expect(names() == fresh() && names().count == 1)
    let used = m.lines[file]!.used
    try add("\(T.js) 7000 Two\t:")
    #expect(names() == fresh() && m.lines[file]!.used == used)
    try add("\nnot a record\n\(T.js) 7000 Three\t:\n")
    #expect(names() == fresh() && names().count == 3 && m.lines[file]!.used > used)
    unlink(file)
    try add("\(T.js) 7000 New\t:\n")
    #expect(names() == fresh() && names().count == 1)
    m.forget()
    unlink(file)
    _ = Sessions.loadSessions(p.state, root: p.dir, memory: m)
    m.forget()
    #expect(m.lines[file] == nil)
  }

  @Test("watch: the icon gets a small state, the panel the whole one, a job's start and end at once") func pushes() throws {
    let p = try Place(), r = try p.connect()
    r.send(["ask": "watch", "panel": false])
    let icon = try #require(r.first("icon"))
    #expect(icon.keys == ["tell", "at", "now", "limits", "readings", "headroom", "agents"])
    #expect(icon["agents"].array.map { $0["pid"] } == [7000])
    let quiet = nowMs()
    let job = Process()
    job.executableURL = URL(fileURLWithPath: builtBinary)
    job.arguments = ["run", "--quiet", "--", "sleep", "1"]
    job.environment = p.env
    job.standardOutput = FileHandle.nullDevice
    job.standardError = FileHandle.nullDevice
    try job.run()
    #expect(!r.lines(4000) { $0.contains { !$0["headroom"]["running"].array.isEmpty } }.isEmpty)
    #expect(nowMs() - quiet < 4000)
    r.send(["ask": "watch", "panel": true])
    let panel = try #require(r.first("panel"))
    #expect(panel.keys.dropFirst() == ["at", "now", "verdict", "reasons", "limits", "readings", "errors", "notes", "headroom", "processes", "agents", "last", "today", "history", "kept"])
    job.waitUntilExit()
    #expect(r.lines(3000) { $0.contains { $0["headroom"]["running"].array.isEmpty && $0["last"].array.count == 1 } }.last?["today"]["runs"] == 1)
    r.send(["ask": "look", "want": "app", "key": "nothing", "to": 7])
    #expect(r.first("none")?["to"] == 7)
  }

  @Test("watch: a reader that stops reading gets the newest state after what was on its way, nothing piles up") func slow() throws {
    let p = try Place(notes: 3000), r = try p.connect()
    r.send(["ask": "watch", "panel": true])
    usleep(1_500_000)
    let other = try p.connect()
    for n in 0..<8 {
      other.send(["ask": "note", "text": .string("last \(n)"), "hours": 1, "project": "p"])
      usleep(400_000)
      Store.wake(p.state)
    }
    usleep(1_000_000)
    let sent = nowMs(), got = r.lines(20000) { $0.last?["notes"].array.contains { $0["text"] == "last 7" } == true }
    let last = try #require(got.last)
    #expect(got.count <= 3)
    #expect(last["notes"].array.contains { $0["text"] == "last 7" })
    #expect(sent - last["now"].jsNum < 4500)
  }

  @Test("watch: when the reader is gone nobody looks any more, and the keeper stays", .enabled(if: isNormalPriority, "this Mac runs the tests at another priority")) func gone() throws {
    let p = try Place()
    var r: Reader? = try p.connect()
    r!.send(["ask": "watch", "panel": true])
    #expect(r!.first("panel") != nil)
    r = nil
    usleep(200_000)
    let db = try Store.open(p.state)
    defer { db.close() }
    func looks() throws -> JSON { try db.prepare("SELECT COUNT(*) AS n FROM memhist").get()!["n"] }
    let n = try looks(), pid = p.keeper
    usleep(4_500_000)
    #expect(try looks() == n)
    #expect(kill(pid, 0) == 0)
  }

  @Test("an older keeper is let go under the turn, and the new one starts at once; older questions keep their version") func older() throws {
    for ask in ["watch", "look", "hello"] { #expect(Wire.SINCE[ask] == Wire.VERSION) }
    for ask in ["run", "facts", "back"] { #expect(Wire.SINCE[ask] == nil) }
    let p = try Place(), path = Wire.address(p.state), old = try Wire.listening(path).get()
    let left = DispatchSemaphore(value: 0)
    Thread.detachNewThread {
      var l = pollfd(fd: old, events: Int16(POLLIN), revents: 0), asked = false
      while !asked, poll(&l, 1, 10000) > 0 {
        let c = accept(old, nil, nil)
        var r = pollfd(fd: c, events: Int16(POLLIN), revents: 0), inbox = Inbox()
        if c >= 0, poll(&r, 1, 10000) > 0 { asked = inbox.read(c).lines.contains { $0["v"] == 2 } }
        if asked { close(old); unlink(path) }
        close(c)
      }
      left.signal()
    }
    let r = try p.connect()
    #expect(left.wait(timeout: .now() + 10) == .success)
    r.send(["ask": "watch", "panel": false])
    #expect(r.first("icon") != nil && p.keeper > 0)
  }

  @Test("what a look learned and cannot be saved does not hold up the jobs") func learns() throws {
    let p = try Place(), db = try Store.open(p.state)
    defer { db.close() }
    let w = Watch(db, env: p.env), learned = try w.look(.status, nil)
    try db.exec("DROP TABLE readings")
    _ = try Book.apply(db, learned + [.note(1, ["text": "kept", "hours": 1])])
    #expect(try db.prepare("SELECT text FROM notes").all().map { $0["text"] } == ["kept"])
  }

  @Test("the sandbox fallback answers what the keeper answers") func alone() throws {
    let p = try Place(), db = try Store.open(p.state)
    defer { db.close() }
    let ask: JSON = ["want": "board"], a = try Watch(db, env: p.env).answer(ask, nil).v
    var b = try JSON.parse(p.run(["board", "--json"]))
    #expect(a.keys.filter { $0 != "now" } == b.keys)
    var c = a["sessions"][0], d = b["sessions"][0]
    (c["ageS"], d["ageS"]) = (nil, nil)
    #expect(c == d, "\(c.stringify()) \(d.stringify())")
  }
}
