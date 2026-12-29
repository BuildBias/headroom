import Foundation
import Testing
@testable import HeadroomCore

fileprivate let T0 = 1800000000000.0
fileprivate let SID = "feed0000-1111-4222-8333-444455556666"
fileprivate let q = Limits.defaults["queue"]

fileprivate func socketOn(_ family: Int32) -> (fd: Int32, port: Int) {
  let fd = socket(family, SOCK_STREAM, 0)
  var a = sockaddr_in6(), n = socklen_t(MemoryLayout<sockaddr_in6>.size)
  if family == AF_INET {
    withUnsafeMutableBytes(of: &a) { $0.bindMemory(to: sockaddr_in.self)[0] = sockaddr_in(sin_len: 16, sin_family: sa_family_t(AF_INET), sin_port: 0, sin_addr: in_addr(s_addr: inet_addr("127.0.0.1")), sin_zero: (0, 0, 0, 0, 0, 0, 0, 0)) }
    n = 16
  } else {
    (a.sin6_len, a.sin6_family, a.sin6_addr) = (UInt8(n), sa_family_t(AF_INET6), in6addr_loopback)
  }
  withUnsafeMutablePointer(to: &a) { p in
    p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
      #expect(bind(fd, $0, n) == 0)
      #expect(getsockname(fd, $0, &n) == 0)
    }
  }
  return (fd, Int(UInt16(bigEndian: a.sin6_port)))
}

@Suite struct ServersTests {
  @Test("ports: listening sockets of a process, IPv4 and IPv6, and gone when closed") func ports() {
    let a = socketOn(AF_INET), b = socketOn(AF_INET6), c = socketOn(AF_INET)
    listen(a.fd, 1)
    listen(b.fd, 1)
    let now = Native.ports(getpid())
    #expect(now.contains(a.port) && now.contains(b.port) && !now.contains(c.port))
    #expect(now == Set(now).sorted())
    close(a.fd)
    #expect(!Native.ports(getpid()).contains(a.port) && Native.ports(getpid()).contains(b.port))
    close(b.fd)
    close(c.fd)
    #expect(Native.ports(getpid()).allSatisfy { ![a.port, b.port].contains($0) })
    #expect(Native.ports(1) == [] && Native.ports(-5) == [])
  }

  func rows(_ later: Double, node: Double, child: Double = 0, extra: [JSON] = []) -> [JSON] {
    let list: [JSON] = [
      ["pid": 7000, "ppid": 1, "ageS": 5000, "cpuS": 30, "pcpu": 0, "rssMB": 20, "name": "claude"],
      ["pid": 7100, "ppid": 7000, "ageS": 100, "cpuS": 0.01, "pcpu": 0, "rssMB": 1, "name": "zsh", "print": "p", "wrapped": true],
      ["pid": 7101, "ppid": 7100, "ageS": 100, "cpuS": .number(node), "pcpu": 0, "rssMB": 50, "name": "node"],
      ["pid": 7102, "ppid": 7101, "ageS": 100, "cpuS": .number(child), "pcpu": 0, "rssMB": 9, "name": "esbuild"],
    ]
    return (list + extra).map { var x = $0; x["ageS"] = .number(x["ageS"].jsNum + later); return x }
  }

  func command(_ rows: [JSON], _ at: Double, _ jobs: [JSON] = []) -> JSON {
    let s: JSON = ["sid": .string(SID), "ppids": [7000], "lastT": 1, "project": "shop", "records": [["t": .number(T0 / 1000 - 100), "ppid": 7000, "name": "Start it", "sid": .string(SID), "u": "t1", "bg": true, "i": 0, "print": "p"]],
                   "ends": [], "subagents": []]
    return Procs.agents(rows, jobs, at: at, sessions: [s])[0]["commands"][0]
  }

  @Test("an agent's command: a task until all of it was quiet once, then a server, also when busy; a task again when it stops listening") func plain() {
    var m = Idle.Memory(), open = [3000, 3001]
    let stall = q["stallSeconds"].jsNum
    func look(_ later: Double, node: Double, child: Double = 0, ends: Bool = false) -> JSON {
      let r = rows(later, node: node, child: child).map { r in var x = r; if ends && r["pid"] == 7100 { x["ends"] = true }; return x }
      return command(m.mark(r, T0 + later * 1000, Limits.defaults) { $0 == 7101 ? open : [] }, T0 + later * 1000)["server"]
    }
    #expect(look(0, node: 5) == .null)
    #expect(look(stall - 5, node: 5.2, child: 3) == .null)
    #expect(look(stall + 5, node: 5.2, child: 3) == .null)
    #expect(look(2 * stall + 5, node: 5.4, child: 3.1, ends: true) == .null)
    #expect(look(2 * stall + 6, node: 5.4, child: 3.1) == ["pid": 7100, "ports": [3000, 3001], "program": "node"])
    #expect(look(2 * stall + 16, node: 15, child: 3.1)["ports"] == [3000, 3001])
    open = []
    #expect(look(2 * stall + 26, node: 15, child: 3.1) == .null)
  }

  @Test("a command that is a Headroom job is what its job is") func ofJob() {
    let r = rows(0, node: 5).map { r in var x = r; x["calm"] = true; if r["pid"] == 7101 { x["ports"] = [3000] }; return x }
    let job: JSON = ["id": 4, "state": "running", "type": "other", "pid": 7101, "childPid": 7102, "startedAt": .number(T0 - 50000)]
    #expect(command(r, T0, [job])["server"] == .null)
    #expect(command(r, T0, [job, ["id": 5]].map { var x = $0; x["ports"] = [3000]; return x })["server"] == ["ports": [3000]])
  }

  @Test("quiet is remembered over a restart of the keeper, also in a table of an older version") func kept() throws {
    let dir = NSTemporaryDirectory() + "headroom-servers-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir)
    defer { db.close() }
    try db.exec("CREATE TABLE idle (pid INTEGER PRIMARY KEY, start INTEGER NOT NULL, cpu_s REAL NOT NULL, since INTEGER NOT NULL, listen INTEGER)")
    let stall = q["stallSeconds"].jsNum
    var last: [JSON] = []
    for later in [0, stall, stall + 5] { last = try Idle.idleRows(db, rows(later, node: 5), T0 + later * 1000, Limits.defaults) { $0 == 7101 ? [3000] : [] } }
    #expect(last.first { $0["pid"] == 7100 }?["calm"] == .null)
    var m = try Idle.Memory(db)
    last = m.mark(rows(stall + 10, node: 5), T0 + (stall + 10) * 1000, Limits.defaults) { _ in [] }
    #expect(last.first { $0["pid"] == 7100 }?["calm"] == .null)
    last = m.mark(rows(2 * stall + 10, node: 5), T0 + (2 * stall + 10) * 1000, Limits.defaults) { _ in [] }
    #expect(last.first { $0["pid"] == 7100 }?["calm"] == true)
    try m.save(db)
    var n = try Idle.Memory(db)
    last = n.mark(rows(2 * stall + 11, node: 9), T0 + (2 * stall + 11) * 1000, Limits.defaults) { _ in [] }
    #expect(last.first { $0["pid"] == 7100 }?["calm"] == true)
    #expect(try db.prepare("SELECT pid, start, cpu_s AS cpuS, since, listen FROM idle").all().count == 3)
  }

  @Test("whose: by responsible process, by the session in its environment; not a system service, a person's own, a job's, an agent or Headroom") func whose() {
    let c = Crowd()
    func add(_ pid: Double, _ ppid: Double, _ name: String, resp: Double, pgid: Double = 0, hidden: Bool = false) {
      var o = Crowd.One(start: 0, program: name)
      (o.ppid, o.pgid, o.name, o.resp, o.isHidden, o.ageS, o.footMB) = (ppid, pgid, name, resp, hidden, 60, 10)
      c.all[pid] = o
    }
    add(100, 1, "claude", resp: 100)
    add(200, 1, "Terminal", resp: 200)
    add(210, 200, "zsh", resp: 200)
    add(211, 210, "claude", resp: 200)
    add(300, 1, "redis-server", resp: 100)
    add(310, 1, "sh", resp: 100)
    add(311, 310, "node", resp: 100)
    add(312, 311, "node", resp: 100)
    add(400, 1, "node", resp: 200)
    add(401, 1, "node", resp: 200)
    add(500, 1, "redis-server", resp: 500)
    add(501, 1, "rapportd", resp: 501, hidden: true)
    add(502, 1, "node", resp: 503)
    add(600, 1, "headroom", resp: 100)
    add(601, 1, "claude", resp: 100)
    add(700, 100, "headroom", resp: 100)
    add(701, 700, "node", resp: 100, pgid: 701)
    add(702, 1, "node", resp: 100, pgid: 701)
    var asked: [Double] = []
    let ports: (Double) -> [Int] = { asked.append($0); return $0 == 310 ? [] : $0 == 312 ? [4001, 4000] : [Int($0)] }
    let list = c.detached([100, 210, 211, 601], jobs: [["pid": 700, "childPid": 701]], sids: [SID], sessions: { $0 == 400 ? ["x", SID] : ["other"] }, ports: ports)
    #expect(list.map { $0["pid"] } == [300, 310, 400])
    #expect(list.map { $0["ports"] } == [[300], [311, 4000, 4001], [400]])
    #expect(list.map { $0["program"] } == ["redis-server", "node", "node"])
    #expect(list.map { $0["owners"] } == [[100], [100], []] && list[2]["session"] == .string(SID))
    #expect(list[1]["pids"] == [310, 311, 312] && list[1]["mb"] == 30)
    #expect(Set(asked).isDisjoint(with: [500, 501, 502, 600, 601, 700, 701, 702, 100, 211]))
  }

  @Test("the session in the environment of a real process") func environment() throws {
    let p = Process(), dir = NSTemporaryDirectory() + "headroom-servers-" + UUID().uuidString
    p.executableURL = URL(fileURLWithPath: builtBinary)
    p.arguments = ["view", "--port", "0"]
    p.environment = ["CODEX_THREAD_ID": SID, "CLAUDE_CODE_SESSION_ID": "other", "HEADROOM_STATE": dir, "PATH": "/usr/bin"]
    p.standardOutput = FileHandle.nullDevice
    try p.run()
    defer {
      p.terminate()
      p.waitUntilExit()
      try? FileManager.default.removeItem(atPath: dir)
    }
    #expect(Set(Shell.sessions(Double(p.processIdentifier))) == [SID, "other"])
    #expect(Shell.sessions(1) == [])
  }

  func job(_ more: JSON = .emptyObject) -> JSON {
    var j: JSON = ["id": 1, "state": "running", "type": "other", "project": "p", "startedAt": .number(T0 - 46800000), "heavy": false]
    for (k, v) in more.entries { j[k] = v }
    return j
  }

  @Test("standing: a server frees its slot as a stalled job does, quiet or busy; the queue decides the same") func standing() {
    let server = job(["ports": [8080, 8081]]), quiet = job(["quietS": 500])
    let s = Admit.standing(server, .emptyObject, q, T0)
    #expect(s["state"] == "server" && s["counted"] == false)
    #expect(Admit.standingText(s) == "server :8080 :8081, up 13h")
    let reading: JSON = ["memory": ["totalBytes": 17179869184, "availableMB": 6000], "cpu": ["cores": 8], "disk": ["freeGB": 200], "battery": ["present": false]]
    let waiting = (2...6).map { n -> JSON in
      let type = n % 2 == 0 ? "test-suite" : "other"
      return ["id": JSON(n), "type": .string(type), "heavy": .bool(n % 2 == 0), "project": "p", "arrivedAt": JSON(n)]
    }
    func decide(_ j: JSON) -> JSON {
      var d = Admit.decide(waiting: waiting, running: [j], reading: reading, verdict: "go", limits: Limits.defaults, now: T0)
      d.remove("running")
      return d
    }
    #expect(decide(server) == decide(quiet))
    #expect(decide(server)["admit"].array.count > 0)
  }

  @Test("types that end stay tasks, as does a command that finished well before") func tasks() {
    for t in ["test-file", "test-suite", "rust-build", "js-build", "browser-sweep", "bench", "xcode", "install"] { #expect(Servers.ends(t)) }
    #expect(!Servers.ends("other") && !Servers.ends("my-own"))
    #expect(Procs.dated(["pid": 1], 0, argv: { _ in ["/bin/zsh", "-lc", "node --test a.test.js"] })["ends"] == true)
    #expect(Procs.dated(["pid": 1], 0, argv: { _ in ["/bin/zsh", "-lc", "node server.js"] })["ends"] == .null)
  }

  @Test("a server's run teaches no finish time; its command is known as a server from the moment it is one") func learns() throws {
    let dir = NSTemporaryDirectory() + "headroom-servers-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir)
    defer { db.close() }
    let done: JSON = ["status": "done", "durationS": 60, "peakMB": 10, "cpuS": 1, "exitCode": 0]
    var served = done
    (served["server"], served["durationS"]) = (true, 50000)
    let row: JSON = ["type": "other", "project": "p", "cmd_key": "k", "id": 3, "arrived_at": 5]
    try Store.record(db, row, served)
    let j: JSON = ["type": "other", "project": "p", "key": "k"]
    func estimate() throws -> JSON { Estimate.estimateOf(try Store.estimates(db, Types.defaultTypes, Limits.defaults, for: [j]), "other", "p", key: "k") }
    #expect(try estimate()["first"] == true)
    #expect(try Store.runs(db, Limits.defaults) == .emptyObject)
    try Store.record(db, row, done)
    #expect(try estimate()["minutes"] == 1)
    #expect(Store.lost(["started_at": 1, "ports": "80"], 5)["server"] == true && Store.lost(["started_at": 1], 5)["server"] == .null)
    try db.prepare("INSERT INTO commands (key, dir, command) VALUES ('k', '/', 'x')").run()
    var live: JSON = ["id": 9, "state": "running", "type": "other", "heavy": 0, "pid": 1, "arrived_at": 1, "heartbeat": 0, "cmd_key": "k", "priority": 0, "forced": 0]
    try Book.put(db, live)
    func known(_ key: String? = "k", _ type: String = "other") throws -> Bool? { try Servers.isKnown(db, type, key, Limits.defaults) }
    #expect(try known() == false && known("other") == nil && known(nil) == nil)
    live["ports"] = Servers.text([80, 443])
    try Book.put(db, live)
    #expect(try known() == true && known("other") == nil && known("k", "test-file") == false)
    #expect(Store.asJob(try db.prepare("SELECT * FROM jobs").get()!)["ports"] == [80, 443])
  }

  @Test("a finish says that a command ends only when it was good, no server's and never quiet for long") func finishes() throws {
    let dir = NSTemporaryDirectory() + "headroom-servers-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir), stall = q["stallSeconds"].jsNum
    defer { db.close() }
    let good: JSON = ["status": "done", "durationS": 1111, "peakMB": 10, "cpuS": 1, "exitCode": 0, "quietMaxS": .number(stall - 1)]
    let cases: [(JSON, Bool?)] = [(.emptyObject, false), (["quietMaxS": .null], false), (["quietMaxS": .number(stall)], nil), (["exitCode": 1], nil), (["status": "lost"], nil), (["instantFail": true], nil), (["server": true], nil)]
    for (i, (more, want)) in cases.enumerated() {
      var r = good
      for (k, v) in more.entries { r[k] = v }
      try Store.record(db, ["type": "other", "project": "p", "cmd_key": .string("k\(i)")], r)
      #expect(try Servers.isKnown(db, "other", "k\(i)", Limits.defaults) == want, "\(more)")
    }
  }

  @Test("a server with a measured time: no time left, not overdue, on the board only its ports and age") func measured() {
    let e: JSON = ["other//k": ["source": "measured", "minutes": 18.5, "usualMinutes": 18.5, "memMB": 10, "cpu": 1, "diskMB": 0]]
    for age in [60.0, 1200, 50000] {
      let j = job(["key": "k", "ports": [8080], "startedAt": .number(T0 - age * 1000)])
      let decision = Admit.decide(running: [j], reading: .emptyObject, verdict: "go", estimates: e, limits: Limits.defaults, now: T0)
      let row = Board.runningRow(j, ["now": .number(T0), "estimates": e, "decision": decision], q)
      #expect(row["standing"] == "server" && row["overdue"] == false && row["remainingS"] == .null && row["overS"] == .null)
      #expect(row["standingText"] == .string("server :8080, up \(Format.roughSpan(age))"))
    }
  }

  @Test("the end of a server says nothing of overdue or stalled") func report() {
    var r: JSON = ["type": "other", "durationS": 50000, "estMinutes": 1, "estBasis": "3 runs", "quietMaxS": 900, "peakMB": 10, "exitCode": 0]
    #expect(Report.warnings(r, ["limits": Limits.defaults]).count == 2)
    r["server"] = true
    #expect(Report.warnings(r, ["limits": Limits.defaults]) == [])
  }

  @Test("the list: jobs, commands, detached ones; names, folders, database") func list() {
    let agents: [JSON] = [
      ["pid": 100, "session": "abcdefgh", "project": "shop", "commands": [["name": "Start api", "ageS": 9, "headroom": ["jobId": 1]], ["name": "Dev server", "ageS": 70, "mb": 5, "server": ["pid": 7, "ports": [3000], "program": "node"]]],
       "subagents": [["commands": [["name": "Run mysql", "ageS": 8, "mb": 6, "server": ["pid": 8, "ports": [3306], "program": "mysqld"]]]]]],
    ]
    let gone: JSON = ["pid": 300, "program": "redis-server", "ports": [6391], "project": .null, "ageS": 5, "mb": 4, "session": .null, "owners": [101, 100]]
    let list = Servers.list(jobs: [job(["ports": [80], "session": "abcdefgh-1", "footMB": 12, "shape": "node api.js"]), job(["id": 2])], agents: agents, detached: [gone], now: T0)
    #expect(list.map { $0["id"] } == [1, "c7", "c8", "p300"])
    #expect(list.map { $0["label"] } == ["Start api", "Dev server", "Run mysql", "redis-server"])
    #expect(list.map { $0["session"] } == ["abcdefgh", "abcdefgh", "abcdefgh", "abcdefgh"])
    #expect(list.map { $0["db"] } == [false, false, true, true])
    #expect(list.map { $0["project"] } == ["p", "shop", "shop", .null] && list[0]["elapsedS"] == 46800 && list[0]["mb"] == 12)
  }
}
