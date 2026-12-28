import Foundation
import Testing
@testable import HeadroomCore

fileprivate func re(_ source: String, _ flags: String = "") -> JSRegExp { try! JSRegExp(source, flags) }

fileprivate let NOW: Double = 1_800_000_000_000
fileprivate let MB: Double = 1048576

fileprivate func tmp() throws -> String {
  let d = NSTemporaryDirectory() + "headroom-shadow-" + UUID().uuidString
  try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
  return d
}

fileprivate let EST: JSON = [
  "xcode": ["memMB": 3000, "cpu": 2, "minutes": 10, "diskMB": 100, "source": "guess", "basis": "guess"],
  "suite/code": ["memMB": 1500, "cpu": 2, "minutes": 5, "diskMB": 100, "source": "measured", "basis": "9 runs"],
  "light": ["memMB": 400, "cpu": 1, "minutes": 1, "diskMB": 100, "source": "guess", "basis": "guess"],
]

fileprivate func reading(_ freePercent: Double) -> JSON {
  ["memory": ["totalBytes": .number(8000 * MB), "freePercent": .number(freePercent), "availableMB": .number(80 * freePercent), "floorMB": 0], "cpu": ["cores": 8], "disk": ["freeGB": 50]]
}

fileprivate func job(_ id: Double, _ type: String, _ extra: JSON = .emptyObject) -> JSON {
  var j: JSON = ["id": .number(id), "type": .string(type), "heavy": .bool(type != "light"), "priority": 0, "arrivedAt": .number(NOW - 60000 + id), "project": "code"]
  for (k, v) in extra.entries { j[k] = v }
  return j
}

fileprivate let LIM = Limits.mergeLimits(Limits.defaults, ["queue": ["reserveFreePercent": 15]])

fileprivate let BUSY = [job(9, "light", ["startedAt": .number(NOW - 30000), "footMB": 400])]
fileprivate let LOOK = Shadow.Lookup(medians: ["suite/code": 900], failed: ["xcode/ios": 2126], outside: ["Build iOS": 1800])

fileprivate func decide(_ c: Shadow.Ctx) -> JSON {
  Admit.decide(waiting: c.waiting, running: c.running, reading: c.reading, verdict: c.verdict, estimates: c.estimates, limits: c.limits, now: c.now)
}

fileprivate func memRow(_ at: Double, _ m: JSON) -> JSON {
  var x = m
  x["at"] = .number(at)
  return x
}

@Suite struct ShadowTests {
  @Test("shadow variants never change the real admit, because, blocked or need")
  func neverChanges() {
    let waiting = [job(1, "xcode", ["project": "ios", "label": "Build iOS"]), job(2, "suite"), job(3, "light")]
    var ctx = Shadow.Ctx(waiting: waiting, running: BUSY, reading: reading(40), verdict: "light", estimates: EST, limits: LIM, now: NOW)
    let real = decide(ctx)
    ctx.decision = real
    ctx.look = LOOK
    let frozen = ctx
    let list = Shadow.shadowFor(ctx)
    #expect(list.count > 0)
    #expect(decide(frozen) == real)
    #expect(ctx.decision == real)
    #expect(ctx.waiting == waiting)
  }

  @Test("shadow records what each variant would admit while memory holds the job behind a running Headroom job")
  func records() {
    let waiting = [job(1, "xcode", ["project": "ios", "label": "Build iOS"])]
    var ctx = Shadow.Ctx(waiting: waiting, running: BUSY, reading: reading(42), verdict: "light", estimates: EST, limits: LIM, now: NOW, look: LOOK)
    let real = decide(ctx)
    #expect(real["blocked"]["1"] == "stuck")
    ctx.decision = real
    let list = Shadow.shadowFor(ctx)
    #expect(JSON(list.map { [$0["variant"], $0["estMB"], $0["roomMB"], $0["realEstMB"], $0["kind"]] as JSON }) == [
      ["measured", 2126, 2160, 3000, "stuck"],
      ["reserve0", 3000, 3360, 3000, "stuck"],
    ])
    var ctx2 = ctx
    ctx2.waiting = [job(2, "suite")]
    ctx2.running = [job(9, "light", ["startedAt": .number(NOW - 30000), "footMB": 400])]
    ctx2.reading = reading(31)
    let d2 = decide(ctx2)
    #expect(d2["blocked"]["2"] == "queue")
    ctx2.decision = d2
    #expect(JSON(Shadow.shadowFor(ctx2).map { [$0["variant"], $0["estMB"], $0["roomMB"]] as JSON }) == [["median", 900, 1280], ["reserve0", 1500, 2480]])
  }

  @Test("one shadow record per job per variant, however often it polls")
  func once() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let d = try Store.open(dir + "/once")
    defer { d.close() }
    let waiting = [job(1, "xcode", ["project": "ios", "label": "Build iOS"])]
    let ctx = Shadow.Ctx(waiting: waiting, running: BUSY, reading: reading(42), verdict: "light", estimates: EST, limits: LIM, now: NOW, look: LOOK)
    for i in 0..<5 {
      var c = ctx
      c.now = NOW + Double(i) * 5000
      c.decision = decide(c)
      try Shadow.saveShadow(d, Shadow.shadowFor(c), NOW + Double(i) * 5000)
    }
    let rows = try d.prepare("SELECT variant, at FROM shadow ORDER BY variant").all()
    #expect(JSON(rows.map { [$0["variant"], $0["at"]] as JSON }) == [["measured", .number(NOW)], ["reserve0", .number(NOW)]])
    var again = ctx
    var w = waiting[0]
    w["arrivedAt"] = .number(NOW + 1)
    again.waiting = [w]
    again.now = NOW + 60000
    again.decision = decide(again)
    try Shadow.saveShadow(d, Shadow.shadowFor(again), NOW + 60000)
    #expect(try d.prepare("SELECT COUNT(*) AS n FROM shadow").get()?["n"] == 4)
  }

  @Test("shadowStep does nothing when no job waits on memory")
  func idle() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let d = try Store.open(dir + "/idle")
    defer { d.close() }
    var ctx = Shadow.Ctx(waiting: [job(1, "light")], reading: reading(60), verdict: "go", estimates: EST, limits: LIM, now: NOW)
    ctx.decision = decide(ctx)
    #expect(try Shadow.shadowStep(d, ctx).isEmpty)
  }

  @Test("memory history keeps 14 days and prunes older rows")
  func history() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let d = try Store.open(dir + "/hist")
    defer { d.close() }
    let day: Double = 86400000
    try Store.saveMemory(d, NOW - 20 * day, ["freePercent": 50, "swapUsedMB": 100, "swapouts": 1, "pressureLevel": 1])
    try Store.saveMemory(d, NOW - 13 * day, ["freePercent": 40, "swapUsedMB": 200, "swapouts": 2, "pageouts": 7, "pressureLevel": 2])
    try Store.saveMemory(d, NOW, ["freePercent": 30, "swapUsedMB": 300, "swapouts": 3, "pressureLevel": 1])
    #expect(JSON(try d.prepare("SELECT at, free_pct, swap_mb, swapouts, pageouts, pressure FROM memhist ORDER BY at").all()) == [
      ["at": .number(NOW - 13 * day), "free_pct": 40, "swap_mb": 200, "swapouts": 2, "pageouts": 7, "pressure": 2],
      ["at": .number(NOW), "free_pct": 30, "swap_mb": 300, "swapouts": 3, "pageouts": nil, "pressure": 1],
    ])
  }

  @Test("swap onsets: free % where swapouts start rising, gaps reset")
  func onsets() {
    let rows: [JSON] = [
      ["at": 0, "free_pct": 40, "swapouts": 100], ["at": 30000, "free_pct": 30, "swapouts": 100], ["at": 60000, "free_pct": 20, "swapouts": 150],
      ["at": 90000, "free_pct": 18, "swapouts": 160], ["at": 120000, "free_pct": 35, "swapouts": 160], ["at": 150000, "free_pct": 25, "swapouts": 170],
      ["at": 900000, "free_pct": 10, "swapouts": 180], ["at": 930000, "free_pct": 12, "swap_mb": 1, "swapouts": nil], ["at": 960000, "free_pct": 12, "swap_mb": 2, "swapouts": nil],
    ]
    #expect(Shadow.swapOnsets(rows) == ["n": 3, "p10": 12, "median": 30, "intervals": 6, "growing": 4])
    #expect(Shadow.windowState([["free_pct": 30, "swap_mb": 100, "swapouts": 5, "pressure": 1], ["free_pct": 12, "swap_mb": 400.25, "swapouts": 9, "pressure": 2]])
      == ["n": 2, "minFree": 12, "maxPressure": 2, "swapGrewMB": 300.3, "swapouts": 4])
  }

  @Test("report: earlier starts, minutes saved, overruns and the Mac in that window")
  func report() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let d = try Store.open(dir + "/report")
    defer { d.close() }
    let job1: JSON = ["id": 7, "arrived_at": .number(NOW - 600000), "type": "xcode", "project": "ios", "started_at": .number(NOW), "label": nil]
    let job2: JSON = ["id": 8, "arrived_at": .number(NOW - 300000), "type": "suite", "project": "code", "started_at": .number(NOW + 120000)]
    try Store.record(d, job1, ["status": "done", "endedAt": .number(NOW + 300000), "durationS": 300, "peakMB": 2400, "cpuS": 1, "exitCode": 0])
    try Store.record(d, job2, ["status": "done", "endedAt": .number(NOW + 180000), "durationS": 60, "peakMB": 800, "cpuS": 1, "exitCode": 0])
    try d.prepare("INSERT INTO jobs (id, state, type, heavy, pid, arrived_at, heartbeat) VALUES (9, 'waiting', 'xcode', 1, 1, ?, ?)").run(.number(NOW - 1000), .number(NOW))
    func s(_ jobId: Double, _ arrivedAt: Double, _ variant: String, _ at: Double, _ room: Double, _ est: Double, _ real: Double, _ type: String, _ project: String, _ kind: String) -> JSON {
      ["jobId": .number(jobId), "arrivedAt": .number(arrivedAt), "variant": .string(variant), "at": .number(at), "roomMB": .number(room), "estMB": .number(est), "realEstMB": .number(real),
       "type": .string(type), "project": .string(project), "kind": .string(kind)]
    }
    try Shadow.saveShadow(d, [
      s(7, NOW - 600000, "measured", NOW - 540000, 2200, 2126, 3000, "xcode", "ios", "stuck"),
      s(7, NOW - 600000, "reserve0", NOW - 480000, 3000, 3000, 3000, "xcode", "ios", "stuck"),
      s(8, NOW - 300000, "median", NOW - 240000, 1000, 900, 1500, "suite", "code", "queue"),
      s(9, NOW - 1000, "median", NOW - 500, 1000, 900, 1500, "xcode", "ios", "queue"),
      s(5, NOW - 9000, "median", NOW - 8000, 1000, 900, 1500, "xcode", "ios", "queue"),
    ], NOW)
    try Store.saveMemory(d, NOW - 540000, ["freePercent": 28, "swapUsedMB": 1000, "swapouts": 10, "pressureLevel": 1])
    try Store.saveMemory(d, NOW - 400000, ["freePercent": 17, "swapUsedMB": 1500, "swapouts": 90, "pressureLevel": 2])
    try Store.saveMemory(d, NOW - 240000, ["freePercent": 20, "swapUsedMB": 1600, "swapouts": 95, "pressureLevel": 2])
    let r = try Shadow.shadowReport(d, Limits.defaults, NOW)
    var v: [String: JSON] = [:]
    for x in r["variants"].array { v[x["variant"].jsText] = x }
    let m = v["measured"]!, r0 = v["reserve0"]!, md = v["median"]!
    #expect([m["jobs"], m["earlier"], m["savedMin"], m["overran"]] == [1, 1, 9, 1])
    #expect(m["list"][0]["mac"] == ["n": 3, "minFree": 17, "maxPressure": 2, "swapGrewMB": 600, "swapouts": 85])
    #expect([r0["jobs"], r0["savedMin"], r0["overran"]] == [1, 8, 0])
    #expect([md["jobs"], md["earlier"], md["savedMin"], md["overran"], md["waiting"], md["gone"]] == [3, 1, 6, 0, 1, 1])
    let text = Shadow.shadowText(r)
    #expect(re("^variant\\s+jobs\\s+earlier\\s+saved_min\\s+overran\\s+waiting\\s+gone\\nmeasured\\s+1\\s+1\\s+9\\s+1\\s+0\\s+0$", "m").test(text))
    #expect(re("^measured\\s+1\\s+xcode\\s+ios\\s+2200\\s+2126\\s+2400\\s+17\\s+600\\s+85\\s+2$", "m").test(text))
    #expect(re("^swap_onset", "m").test(text))
  }

  @Test("measured lookup: outside peaks by command name, failed runs by type and project, medians")
  func lookup() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let d = try Store.open(dir + "/lookup")
    defer { d.close() }
    try FileManager.default.createDirectory(atPath: dir + "/lookup/now", withIntermediateDirectories: true)
    try Data("1797251185 3942 Build iOS\t: =toolu_a - 0\n1797251195 3942 Build iOS\t: =toolu_b - 0\n1797251199 3942 Build iOS\t: =toolu_c - 0\n".utf8)
      .write(to: URL(fileURLWithPath: dir + "/lookup/now/sess-1"))
    let ins = try d.prepare("INSERT INTO cmdpeaks (id, session, peak_mb, peak_cpu, seen_at, headroom) VALUES (?, ?, ?, 1, ?, ?)")
    try ins.run("toolu_a", "sess-1", 1700, .number(NOW), 0)
    try ins.run("toolu_b", "sess-1", 1900, .number(NOW), 0)
    try ins.run("toolu_c", "sess-1", 60, .number(NOW), 1)
    for (peakMB, exitCode) in [(1000.0, 0.0), (1200, 0), (2000, 0), (2126, 65)] {
      try Store.record(d, ["id": 1, "arrived_at": .number(NOW), "type": "xcode", "project": "ios", "started_at": .number(NOW)], ["status": "done", "durationS": 1, "peakMB": .number(peakMB), "cpuS": 1, "exitCode": .number(exitCode)])
    }
    let look = try Shadow.buildLookup(d, Limits.defaults)
    #expect(look.outside["Build iOS"] == 1900)
    #expect(look.failed["xcode/ios"] == 2126)
    #expect(look.medians["xcode/ios"] == 1200)
  }

  @Test("wait lines reprint when the kind of reason changes, not its numbers; sizes in 0.1 GB") func stuckLines() {
    let j: JSON = ["id": 4, "type": "xcode", "heavy": true, "project": "ios", "arrivedAt": .number(NOW)]
    func ctx(_ afterMB: Double, _ because: String = "x") -> JSON {
      ["waiting": [j], "running": [], "estimates": EST, "now": .number(NOW),
       "decision": ["admit": [], "because": ["4": .string(because)], "blocked": ["4": "stuck"], "need": ["4": ["resource": "memory", "needMB": 3000, "roomMB": .number(afterMB), "afterMB": .number(afterMB)]]]]
    }
    #expect(Run.shownKey(j, ctx(1234)) == Run.shownKey(j, ctx(1249)))
    #expect(Run.shownKey(j, ctx(1234, "stuck: needs 3000 MB, room for 1234 MB even after Headroom jobs end")) == Run.shownKey(j, ctx(1500, "stuck: needs 3000 MB, room for 1500 MB even after Headroom jobs end")))
    #expect(Run.waitLines(j, ctx(1234))[0] == "headroom: stuck: needs 3.0 GB (guess), room 1.2 GB even after Headroom jobs end")
    func queued(_ b: String) -> JSON {
      var c = ctx(0)
      c["decision"] = ["admit": [], "because": ["4": .string(b)], "blocked": ["4": "queue"], "need": .emptyObject]
      return c
    }
    #expect(Run.shownKey(j, queued("needs 1500 MB, room for 1238 MB")) == Run.shownKey(j, queued("needs 1500 MB, room for 1241 MB")))
    #expect(Run.shownKey(j, queued("needs 1500 MB, room for 1238 MB")) == Run.shownKey(j, queued("needs 1500 MB, room for 1338 MB")))
    #expect(Run.shownKey(j, queued("needs 1500 MB, room for 1238 MB")) != Run.shownKey(j, queued("behind an earlier heavy job")))
    #expect(Run.shownKey(j, ctx(1234, "needs 1500 MB, room for 1238 MB")) != Run.shownKey(j, queued("needs 1500 MB, room for 1238 MB")))
    #expect(Run.roundSizes("needs 1500 MB, room for 1238 MB") == "needs 1.5 GB, room for 1.2 GB")
  }

  @Test("hook names a stuck wait with its need") func stuckText() {
    #expect(Hook.stuckText(["resource": "memory", "needMB": 3000, "roomMB": 900, "afterMB": 1234]) == "stuck: needs 3.0 GB, room 1.2 GB even after Headroom jobs end")
    #expect(Hook.stuckText(["resource": "disk", "needMB": 60000, "roomMB": 0, "afterMB": -5]) == "stuck: needs 60.0 GB disk, free above the floor 0.0 GB even after Headroom jobs end")
  }
}
