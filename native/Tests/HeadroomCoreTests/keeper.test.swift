import Foundation
import Testing
@testable import HeadroomCore

struct Luck: RandomNumberGenerator {
  var s: UInt64
  mutating func next() -> UInt64 {
    s = s &* 6364136223846793005 &+ 1442695040888963407
    let x = (s ^ (s >> 33)) &* 0xff51afd7ed558ccd
    return x ^ (x >> 33)
  }
}

final class World {
  enum Client: Equatable { case calls, waits, works(Double), cut(Double), ends(JSON), ended }
  enum Act: Equatable { case join(Int), end(Int), die(Int), back(Int), again(Int), look, seen, write, report, tick, crash, poll(Int) }
  enum Fault { case none, tellsBeforeSaving, forgetsRows, blindToOld, ignoresBasis, losesPlace }

  let db: Database, dir: String, fault: Fault, limits: JSON, olds: Int
  let me = Double(getpid()), start = Native.startTime(getpid())!
  var kinds: [String], clients: [Client], arrived: [Double?], held: [Bool], began: [Bool], started: [Int]
  var keeper = Keeper(), sight: Sight, promises = Promises()
  var waitsForNoted: Set<Int> = [], given: Set<Int> = []
  var most: Double { limits["queue"]["maxHeavy"].asDouble ?? .infinity }
  var wantsLook = false, looked: Look?, written: Saved?, saving: [Change]?
  var now: Double = 1_800_000_000_000
  var broken: [String] = [], crashes = 0

  init(_ kinds: [String], olds: Int, maxHeavy: Double?, fault: Fault = .none) throws {
    self.kinds = kinds
    self.olds = olds
    self.fault = fault
    dir = NSTemporaryDirectory() + "headroom-line-" + UUID().uuidString
    try mkdirp(dir)
    try writeText(dir + "/fake.json", #"{"memory":{"totalBytes":68719476736,"freePercent":80,"availableMB":60000},"cpu":{"cores":64,"load":[1,1,1],"perCore":0.1},"disk":{"freeGB":500},"battery":{"present":false},"thermal":{}}"#)
    db = try Store.open(dir)
    sight = Sight(db, env: ["HEADROOM_STATE": dir, "HEADROOM_FAKE_READING": dir + "/fake.json", "HEADROOM_CONFIG": dir + "/none"])
    limits = Limits.mergeLimits(Limits.defaults, ["queue": ["maxHeavy": maxHeavy.map { .number($0) } ?? .null]])
    let n = kinds.count
    clients = Array(repeating: .calls, count: n)
    arrived = Array(repeating: nil, count: n)
    held = Array(repeating: false, count: n)
    began = held
    started = Array(repeating: 0, count: n)
  }

  deinit {
    db.close()
    try? FileManager.default.removeItem(atPath: dir)
  }

  func isOld(_ i: Int) -> Bool { i >= kinds.count - olds }

  func row(_ i: Int) -> JSON {
    ["type": .string(kinds[i]), "heavy": .number(kinds[i] == "install" ? 0 : 1), "label": .string("c\(i)"), "project": "p", "cmd": "x", "priority": 0, "forced": 0,
     "pid": .number(me), "pid_start": .number(start), "arrived_at": .number(arrived[i]!), "state": "waiting"]
  }

  func fail(_ what: String) { if !broken.contains(what) { broken.append(what) } }

  func working(_ i: Int) -> Bool { if case .works = clients[i] { return true }; if case .cut = clients[i] { return true }; return false }

  func gives(_ i: Int) throws {
    if !given.insert(i).inserted || kinds[i] == "install" { return }
    let busy = clients.indices.filter { $0 != i && kinds[$0] != "install" && (working($0) || given.contains($0) && clients[$0] == .waits) }
    let rows = try table()
    for k in clients.indices where k != i && held[k] && kinds[k] != "install" && [.waits, .calls].contains(clients[k]) && arrived[k]! < arrived[i]! {
      let fits = !(busy + [i, k]).contains { kinds[$0] == "bench" } && Double(busy.count + 1) < most
      if !fits, rows.first(where: { $0["arrived_at"] == .number(arrived[k]!) })?["state"] == "waiting" { fail("overtaken") }
    }
  }

  func startsNow(_ i: Int, _ id: Double) throws {
    try gives(i)
    started[i] += 1
    if started[i] > 1 { fail("started twice") }
    clients[i] = .works(id)
    let busy = clients.indices.filter { working($0) && kinds[$0] != "install" }
    if busy.contains(where: { kinds[$0] == "bench" }) && busy.count > 1 { fail("a bench is not alone") }
    if Double(busy.count) > most { fail("more heavy jobs than allowed") }
  }

  func hears(_ i: Int, _ tell: JSON) throws {
    guard clients[i] != .ended else { return }
    if tell["tell"] == "noted" {
      clients[i] = .ended
      return try leave(i)
    }
    if tell["tell"] == "hold" { held[i] = true }
    if tell["tell"] == "start" {
      try startsNow(i, tell["id"].jsNum)
      began[i] = true
      try on(.fields(i, ["child_pid": .number(me), "started_at": .number(now)]))
    }
  }

  func on(_ e: Keeper.Event) throws {
    for x in keeper.on(e, now) {
      switch x {
      case .tell(let c, let t): if fault == .tellsBeforeSaving { try hears(c, t) } else { promises.hold(c, t) }
      case .change(let c):
        if fault == .ignoresBasis, case .put(let n, let r, _) = c { promises.add(.put(n, r, basis: nil)) } else { promises.add(c) }
      case .look: wantsLook = true
      case .shadow: break
      }
    }
  }

  func table() throws -> [JSON] { try db.prepare("SELECT * FROM jobs ORDER BY id").all() }

  func acts() -> [Act] {
    var out: [Act] = []
    for i in clients.indices {
      switch clients[i] {
      case .calls: if i == 0 || arrived[i - 1] != nil { out.append(.join(i)) }
      case .waits: out.append(isOld(i) ? .poll(i) : .die(i))
      case .works: out += [.end(i), .die(i)]
      case .cut: out += [.back(i), .die(i)]
      case .ends: if !waitsForNoted.contains(i) { out.append(.again(i)) }
      case .ended: break
      }
    }
    if looked != nil { out.append(.seen) } else if wantsLook || keeper.isWaiting { out.append(.look) }
    if written != nil { out.append(.report) } else if saving != nil { out.append(.write) }
    if !keeper.seats.isEmpty { out.append(.tick) }
    return out
  }

  func leave(_ i: Int) throws {
    promises.forget(i)
    try on(.left(i))
  }

  var log: [String] = []

  func act(_ a: Act) throws {
    now += 10
    log.append("\(a)")
    switch a {
    case .join(let i):
      let first = arrived[i] == nil
      if first || fault == .losesPlace { arrived[i] = first ? now : arrived[i] }
      clients[i] = .waits
      if isOld(i) {
        var r = row(i)
        r["heartbeat"] = .number(now)
        let keys = r.entries.map(\.key)
        try db.prepare("INSERT INTO jobs (\(keys.joined(separator: ", "))) VALUES (\(keys.map { _ in "?" }.joined(separator: ", ")))").run(keys.map { r[$0] })
        return
      }
      var r = row(i)
      if !first && fault == .losesPlace { r["arrived_at"] = .number(now) }
      try on(.join(i, r, maxWait: nil))
    case .poll(let i):
      try db.tx {
        try Store.sweep(db, now)
        let q = try Store.queue(db)
        let d = Admit.decide(waiting: q["waiting"].array, running: q["running"].array, reading: try sight.reading(now, maxAge: 0)["readings"], verdict: "go", limits: limits, now: now)
        for id in d["admit"].array {
          if let k = clients.indices.first(where: { k in q["waiting"].array.contains { $0["id"] == id && $0["label"] == .string("c\(k)") } }) { try gives(k) }
          try db.prepare("UPDATE jobs SET state = 'running', started_at = ? WHERE id = ? AND state = 'waiting'").run(.number(now), id)
        }
      }
      guard let mine = try table().first(where: { $0["arrived_at"] == .number(arrived[i]!) }) else { return fail("an old run lost its row") }
      if mine["state"] == "waiting" { held[i] = true } else { try startsNow(i, mine["id"].jsNum) }
      began[i] = began[i] || mine["state"] == "running"
    case .end(let i):
      guard case .works(let id) = clients[i] else { return }
      clients[i] = .ended
      if isOld(i) {
        try db.tx {
          let r = try table().first { $0["id"].jsNum == id }!
          try Store.record(db, r, ["status": "done", "exitCode": 0])
          try db.prepare("DELETE FROM jobs WHERE id = ?").run(.number(id))
        }
        wantsLook = true
        return
      }
      try on(.over(i))
      var r = keeper.seats.first { $0.conn == i }!.row
      r["state"] = "finishing"
      clients[i] = .ends(r)
      waitsForNoted.insert(i)
      try on(.done(i, .emptyObject, ["status": "done", "exitCode": 0]))
    case .again(let i):
      guard case .ends(let r) = clients[i] else { return }
      waitsForNoted.insert(i)
      try on(.done(i, r, ["status": "done", "exitCode": 0]))
    case .die(let i):
      let was = clients[i]
      clients[i] = .ended
      if isOld(i) {
        try db.prepare("UPDATE jobs SET pid_start = 1 WHERE arrived_at = ?").run(.number(arrived[i]!))
        return
      }
      if case .cut = was {
        if let r = keeper.missing.first(where: { $0["arrived_at"] == .number(arrived[i]!) }) { try on(.gone(r["id"].jsNum)) }
      } else { try leave(i) }
    case .back(let i):
      guard case .cut(let id) = clients[i] else { return }
      clients[i] = .works(id)
      var r = row(i)
      for (k, v) in ["id": .number(id), "state": "running", "child_pid": .number(me), "started_at": .number(now)] as [String: JSON] { r[k] = v }
      try on(.back(i, r))
    case .look:
      wantsLook = false
      let (look, changes) = try sight.look(keeper.jobs, seats: Set(keeper.seats.map(\.conn)), fresh: true, now)
      looked = look
      looked!.limits = limits
      if fault == .blindToOld { looked!.old = [] }
      changes.forEach { promises.add($0) }
    case .seen:
      let l = looked!
      looked = nil
      try on(.seen(l))
    case .write: written = try Book.apply(db, saving!, now)
    case .report:
      let r = written!
      (written, saving) = (nil, nil)
      for (c, t) in promises.saved(r) { try hears(c, t) }
      if !r.refused.isEmpty { try on(.refused(r.refused, taken: r.taken, top: r.top)) }
    case .tick: try on(.tick)
    case .crash:
      crashes += 1
      waitsForNoted = []
      (looked, written, saving, wantsLook, promises) = (nil, nil, nil, true, Promises())
      let (missing, next) = try Book.begin(db, now)
      keeper = Keeper(missing: fault == .forgetsRows ? [] : missing, next: next)
      for i in clients.indices where !isOld(i) {
        if clients[i] == .waits { clients[i] = .calls }
        if case .works(let id) = clients[i] { clients[i] = .cut(id) }
      }
      for r in missing where clients.indices.contains(where: { clients[$0] == .ended && arrived[$0].map { .number($0) } == r["arrived_at"] }) { try on(.gone(r["id"].jsNum)) }
    }
    if saving == nil, let batch = promises.begin() { saving = batch }
  }

  func walk(_ steps: Int, _ d: inout Luck) throws {
    for _ in 0..<steps where broken.isEmpty {
      try act(d.next() % 25 == 0 && crashes < 3 ? .crash : acts().filter { a in if case .die = a { return d.next() % 4 == 0 }; return true }.randomElement(using: &d) ?? .tick)
    }
    var left = 3000
    while broken.isEmpty, clients.contains(where: { $0 != .ended }) || saving != nil || looked != nil {
      left -= 1
      if left == 0 { return fail("starved: \(clients) \(try table().map { "\($0["id"]) \($0["label"]) \($0["state"]) \($0["heartbeat"])" }) \(keeper.seats.map(\.id)) \(keeper.missing.count)") }
      try act(acts().filter { a in if case .die = a { return false }; return true }.randomElement(using: &d)!)
    }
    if !broken.isEmpty { return }
    try act(.look)
    while saving != nil { try act(written == nil ? .write : .report) }
    if try !table().isEmpty { fail("a row stayed") }
    let runs = try db.prepare("SELECT label, status FROM ledger").all().map { $0["label"].jsText }
    for i in clients.indices {
      let n = runs.filter { $0 == "c\(i)" }.count
      if n > 1 { fail("recorded twice") }
      if began[i] && n == 0 { fail("a run was lost") }
    }
  }
}

@Suite struct KeeperTests {
  static func broken(_ walks: Int, _ seed: UInt64, olds: Int, fault: World.Fault = .none) throws -> [String] {
    var d = Luck(s: seed)
    for n in 0..<walks {
      let kinds = (0..<Int.random(in: 2...6, using: &d)).map { _ in ["bench", "test-suite", "test-suite", "install"].randomElement(using: &d)! }
      let world = try World(kinds, olds: min(olds, kinds.count - 1), maxHeavy: [nil, 1, 2].randomElement(using: &d)!, fault: fault)
      try world.walk(Int.random(in: 10...80, using: &d), &d)
      if !world.broken.isEmpty { return world.broken.map { "walk \(n) \(kinds) \($0): \(world.log.filter { !$0.hasPrefix("tick") }.prefix(120).joined(separator: " "))" } }
    }
    return []
  }

  static let walks = Int(ProcessInfo.processInfo.environment["HEADROOM_WALKS"] ?? "") ?? 150

  @Test("random arrivals, ends, deaths and keeper crashes: benches run alone, limits hold, nobody is overtaken, lost, started or recorded twice, nobody starves", arguments: 1...4)
  func queue(seed: Int) throws { #expect(try Self.broken(Self.walks, UInt64(seed), olds: 0) == []) }

  @Test("the same beside runs of an older version that decide for themselves", arguments: 5...8)
  func mixed(seed: Int) throws { #expect(try Self.broken(Self.walks, UInt64(seed), olds: 2) == []) }

  @Test("each broken rule is caught", arguments: [World.Fault.tellsBeforeSaving, .forgetsRows, .blindToOld, .ignoresBasis, .losesPlace])
  func faults(fault: World.Fault) throws { #expect(try Self.broken(3000, 9, olds: fault == .losesPlace ? 0 : 2, fault: fault) != []) }

  static func row(_ type: String, _ at: Double, heavy: Bool = true) -> JSON {
    ["type": .string(type), "heavy": .number(heavy ? 1 : 0), "label": "a", "project": "p", "cmd": "x", "pid": .number(Double(getpid())), "arrived_at": .number(at), "priority": 0, "forced": 0]
  }

  static func look(_ keeper: Keeper) -> Look {
    var l = Look()
    l.seats = Set(keeper.seats.map(\.conn))
    l.reading = ["readings": ["memory": ["totalBytes": 68719476736, "freePercent": 80, "availableMB": 60000], "cpu": ["cores": 64, "perCore": 0.1], "disk": ["freeGB": 500]], "verdict": "go"]
    return l
  }

  static func tells(_ out: [Keeper.Effect], _ conn: Int) -> [JSON] { out.compactMap { if case .tell(conn, let t) = $0 { return t } else { return nil } } }

  @Test("a waiting run hears its place once, again after statusEverySeconds, and gives up after its longest wait")
  func waits() {
    var k = Keeper()
    _ = k.on(.join(1, Self.row("bench", 0), maxWait: nil), 0)
    _ = k.on(.join(2, Self.row("bench", 1), maxWait: 40), 1)
    let first = k.on(.seen(Self.look(k)), 100)
    #expect(Self.tells(first, 1).map { $0["tell"].jsText } == ["start"])
    #expect(Self.tells(first, 2).first?["lines"].array.first?.jsText.contains("waiting, 1 of 1 in line") == true)
    #expect(k.deadline == 40001)
    #expect(Self.tells(k.on(.seen(Self.look(k)), 1000), 2).isEmpty)
    #expect(Self.tells(k.on(.seen(Self.look(k)), 30200), 2).map { $0["tell"].jsText } == ["hold"])
    let last = Self.tells(k.on(.seen(Self.look(k)), 40001), 2)
    #expect(last.map { $0["tell"].jsText } == ["gaveup"])
    #expect(k.seats.count == 1)
  }

  @Test("a run that joins again while the keeper looks is not overtaken") func backWhileLooking() {
    var first = Self.row("bench", 0)
    for (key, v) in ["id": 1, "state": "waiting"] as [String: JSON] { first[key] = v }
    var k = Keeper(missing: [first], next: 2)
    _ = k.on(.join(2, Self.row("bench", 1), maxWait: nil), 1)
    let look = Self.look(k)
    _ = k.on(.join(3, first, maxWait: nil), 2)
    #expect(Self.tells(k.on(.seen(look), 3), 2).isEmpty)
    let out = k.on(.seen(Self.look(k)), 4)
    #expect(Self.tells(out, 3).map { $0["tell"].jsText } == ["start"] && Self.tells(out, 2).map { $0["tell"].jsText } == ["hold"])
  }

  @Test("memory, CPU and quiet are saved together at the next tick, a child at once")
  func coalesces() {
    var k = Keeper()
    _ = k.on(.join(1, Self.row("bench", 0), maxWait: nil), 0)
    _ = k.on(.seen(Self.look(k)), 1)
    #expect(k.on(.fields(1, ["child_pid": 7]), 2).count == 1)
    for n in 0..<5 { #expect(k.on(.fields(1, ["peak_mb": .number(Double(n))]), 3).isEmpty) }
    #expect(k.on(.tick, 4).count == 2)
    #expect(k.on(.tick, 5).count == 1)
  }

  @Test("the memory floor from remembered onsets equals the one read anew") func floor() throws {
    let dir = NSTemporaryDirectory() + "headroom-floor-" + UUID().uuidString
    let db = try Store.open(dir)
    defer { db.close(); try? FileManager.default.removeItem(atPath: dir) }
    try writeText(dir + "/fake.json", #"{"memory":{"totalBytes":17179869184,"freePercent":60,"availableMB":9000},"cpu":{"cores":8,"perCore":0.1},"disk":{"freeGB":500}}"#)
    let sight = Sight(db, env: ["HEADROOM_STATE": dir, "HEADROOM_FAKE_READING": dir + "/fake.json", "HEADROOM_CONFIG": dir + "/none"])
    var now = nowMs(), d = Luck(s: 3)
    for n in 0..<40 {
      now += Double.random(in: 100...90_000, using: &d).rounded()
      try db.prepare("INSERT INTO memhist (at, avail_mb, onset_mb) VALUES (?, 100, ?)").run(.number(now - Double.random(in: 0...3000, using: &d).rounded()), n % 3 == 0 ? .number(Double(500 + n * 7)) : .null)
      let kept = try sight.reading(now, maxAge: 0)["readings"]["memory"], m = try JSON.parse(readText(dir + "/fake.json")!)["memory"]
      #expect(try kept == Store.memoryFacts(db, m, Limits.defaults, now))
    }
  }

  @Test("a message of a newer version: the keeper saves what it has and leaves, the next command starts another") func newer() throws {
    let dir = NSTemporaryDirectory() + "headroom-newer-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: dir) }
    func notes() throws -> pid_t {
      let p = Process()
      p.executableURL = URL(fileURLWithPath: builtBinary)
      p.arguments = ["notes"]
      p.environment = ProcessInfo.processInfo.environment.merging(["HEADROOM_STATE": dir, "HEADROOM_CONFIG": dir + "/none"]) { $1 }
      p.standardOutput = FileHandle.nullDevice
      try p.run()
      p.waitUntilExit()
      return try #require(readText(dir + "/keeper.lock").flatMap { pid_t($0.jsTrim) })
    }
    let first = try notes(), fd = try Wire.connected(Wire.address(dir)).get()
    defer { close(fd) }
    let text = Wire.bytes(["v": .number(Wire.VERSION), "ask": "note", "text": "kept", "hours": 1]) + Wire.bytes(["v": .number(Wire.VERSION + 1), "ask": "x"])
    #expect(text.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) } == text.count)
    let until = nowMs() + 10_000
    while kill(first, 0) == 0 && nowMs() < until { usleep(10_000) }
    #expect(kill(first, 0) != 0)
    #expect(try notes() != first)
    let db = try Store.open(dir)
    defer { db.close() }
    #expect(try db.prepare("SELECT text FROM notes").all().map { $0["text"] } == ["kept"])
  }

  @Test("an end that is told twice is one run in the ledger, and a run swept as lost becomes done")
  func endsOnce() throws {
    let dir = NSTemporaryDirectory() + "headroom-book-" + UUID().uuidString
    let db = try Store.open(dir)
    defer { db.close(); try? FileManager.default.removeItem(atPath: dir) }
    var row = Self.row("bench", 5)
    for (key, v) in ["id": 9, "state": "running", "started_at": 6, "heartbeat": 0] as [String: JSON] { row[key] = v }
    _ = try Book.apply(db, [.put(1, row, basis: nil)])
    _ = try Book.apply(db, [.end(nil, row, Store.lost(row, 7))])
    let first = try Book.apply(db, [.end(1, row, ["status": "done", "exitCode": 0])]).more[1]?["run"]
    let second = try Book.apply(db, [.end(1, row, ["status": "done", "exitCode": 0])]).more[1]?["run"]
    #expect(first == second)
    #expect(try db.prepare("SELECT status FROM ledger").all().map { $0["status"].jsText } == ["done"])
    #expect(try db.prepare("SELECT * FROM jobs").all().isEmpty)
  }
}
