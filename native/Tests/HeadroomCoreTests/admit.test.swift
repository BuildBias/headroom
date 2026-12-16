import Testing
@testable import HeadroomCore

final class JobIds {
  var n = 0
  func next() -> Int { n += 1; return n }
}

@Suite struct AdmitTests {
  let NOW: Double = 1_000_000_000
  let EST: JSON = [
    "heavy": ["memMB": 1500, "cpu": 4, "minutes": 10, "diskMB": 400],
    "big": ["memMB": 2500, "cpu": 6, "minutes": 8, "diskMB": 3000],
    "huge": ["memMB": 9000, "cpu": 4, "minutes": 5, "diskMB": 100],
    "light": ["memMB": 400, "cpu": 1, "minutes": 1, "diskMB": 100],
    "disky": ["memMB": 400, "cpu": 1, "minutes": 1, "diskMB": 60000],
    "bench": ["memMB": 800, "cpu": 4, "minutes": 5, "diskMB": 100],
  ]
  let defaults = Limits.defaults
  let open = Limits.mergeLimits(Limits.defaults, ["queue": ["maxHeavy": .null, "maxLight": .null]])
  let counter = JobIds()
  let minute: Double = 60_000

  func reading(_ freePercent: Double = 60, _ freeGB: Double = 50, _ cores: Double = 8) -> JSON {
    ["memory": ["totalBytes": .number(8 * 1073741824), "freePercent": .number(freePercent), "availableMB": .number(8192 * freePercent / 100), "floorMB": .number(8192 * 0.15)],
     "cpu": ["cores": .number(cores)], "disk": ["freeGB": .number(freeGB)]]
  }

  func job(_ type: String, _ extra: JSON = .emptyObject) -> JSON {
    let n = counter.next()
    var j: JSON = ["id": .number(Double(n)), "type": .string(type), "heavy": .bool(["heavy", "big", "huge", "bench"].contains(type)), "priority": 0, "arrivedAt": .number(NOW - 1000 + Double(n))]
    for (k, v) in extra.entries { j[k] = v }
    return j
  }

  func run(_ type: String, _ extra: JSON = .emptyObject) -> JSON {
    var e: JSON = ["startedAt": .number(NOW - 30_000), "footMB": EST[type]["memMB"]]
    for (k, v) in extra.entries { e[k] = v }
    return job(type, e)
  }

  func go(waiting: [JSON] = [], running: [JSON] = [], reading r: JSON? = nil, verdict: JSON = "go", limits: JSON? = nil) -> JSON {
    Admit.decide(waiting: waiting, running: running, reading: r ?? reading(), verdict: verdict, estimates: EST, limits: limits ?? defaults, now: NOW)
  }

  func ids(_ js: [JSON]) -> JSON { .array(js.map { $0["id"] }) }
  func k(_ j: JSON) -> String { j["id"].jsText }

  @Test("rule 1: stop admits nothing, not even forced jobs") func rule1() {
    let w = [job("light"), job("heavy", ["force": true])]
    let d = go(waiting: w, verdict: "stop")
    #expect(d["admit"] == [])
    #expect(d["because"][k(w[0])] == "the Mac says stop")
    #expect(d["blocked"][k(w[1])] == "mac")
  }

  @Test("rule 2: priority, then arrival; heavy never overtaken by a later heavy") func rule2() {
    let a = job("heavy"), b = job("heavy", ["priority": 5])
    #expect(go(waiting: [a, b], reading: reading(42))["admit"] == ids([b]))
    let first = job("big"), later = job("heavy")
    let d = go(waiting: [first, later], running: [run("light")], reading: reading(42))
    #expect(d["admit"] == [])
    #expect(d["because"][k(first)].jsText.contains("needs 2500 MB"))
    #expect(d["because"][k(later)] == "behind an earlier heavy job")
  }

  @Test("rule 2: light jobs may pass a waiting heavy job") func rule2Light() {
    let h = job("big"), l = job("light")
    let d = go(waiting: [h, l], running: [run("light")], reading: reading(42))
    #expect(d["admit"] == ids([l]))
    #expect(d["blocked"][k(h)] == "queue")
  }

  @Test("rule 3: no job-count caps by default; a config can set them, shown as your setting") func rule3() {
    let h = job("heavy")
    #expect(go(waiting: [h], running: [run("heavy")], reading: reading(80))["admit"] == ids([h]))
    let one = Limits.mergeLimits(defaults, ["queue": ["maxHeavy": 1, "maxLight": 4]])
    let h1 = job("heavy")
    let d = go(waiting: [h1], running: [run("heavy")], reading: reading(80), limits: one)
    #expect(d["admit"] == [])
    #expect(d["because"][k(h1)] == "1 heavy job running, at most 1 (your setting)")
    #expect(d["blocked"][k(h1)] == "queue")
    let ls = [job("light"), job("light"), job("light"), job("light"), job("light")]
    let d2 = go(waiting: ls, limits: one)
    #expect(d2["admit"] == ids(Array(ls[0..<4])))
    #expect(d2["because"][k(ls[4])] == "4 light jobs running, at most 4 (your setting)")
    let raised = Limits.mergeLimits(defaults, ["queue": ["maxHeavy": 3]])
    let h3 = job("heavy")
    #expect(go(waiting: [h3], running: [run("heavy"), run("heavy"), run("heavy")], reading: reading(80), limits: raised)["because"][k(h3)] == "3 heavy jobs running, at most 3 (your setting)")
    let ls2 = [job("light"), job("light"), job("light"), job("light"), job("light")]
    #expect(go(waiting: ls2)["admit"] == ids(ls2))
  }

  @Test("rule 3: heavy jobs that fit start together; the next waits for memory") func rule3Together() {
    let hs = [job("heavy"), job("heavy"), job("heavy"), job("heavy")]
    let d = go(waiting: hs, reading: reading(80), limits: open)
    #expect(d["admit"] == ids(Array(hs[0..<3])))
    #expect(d["because"][k(hs[3])] == "needs 1500 MB, room for 825 MB")
    #expect(d["blocked"][k(hs[3])] == "queue")
    #expect(d["need"][k(hs[3])] == ["resource": "memory", "needMB": 1500, "roomMB": 825, "afterMB": 5325])
    let fourth = job("heavy")
    let ramping = (0..<3).map { _ in run("heavy", ["startedAt": .number(NOW - 10_000), "footMB": nil]) }
    let d2 = go(waiting: [fourth], running: ramping, reading: reading(80), limits: open)
    #expect(d2["admit"] == [])
    #expect(d2["because"][k(fourth)] == "needs 1500 MB, room for 825 MB")
  }

  @Test("rule 3: a bench waits for heavy jobs to end, then runs alone") func rule3Bench() {
    let b = job("bench"), later = job("heavy"), l = job("light")
    let d = go(waiting: [b, later, l], running: [run("heavy")])
    #expect(d["admit"] == ids([l]))
    #expect(d["because"][k(b)] == "1 heavy job running, a bench runs alone")
    #expect(d["blocked"][k(b)] == "queue")
    #expect(d["because"][k(later)] == "behind an earlier heavy job")
    let busy = job("bench")
    let d2 = go(waiting: [busy], running: (0..<5).map { _ in run("light") })
    #expect(d2["admit"] == [])
    #expect(d2["because"][k(busy)] == "needs 4 cores, Headroom jobs use 5 of 8, a bench runs alone")
    let h = job("heavy"), l2 = job("light")
    let d3 = go(waiting: [h, l2], running: [run("bench")])
    #expect(d3["admit"] == ids([l2]))
    #expect(d3["because"][k(h)] == "a bench is running alone")
    let first = job("bench"), next = job("heavy")
    let d4 = go(waiting: [first, next])
    #expect(d4["admit"] == ids([first]))
    #expect(d4["because"][k(next)] == "a bench is running alone")
    #expect(go(waiting: [job("bench")], running: [run("light")])["admit"].array.count == 1)
  }

  @Test("rule 4: memory room is available minus the floor minus what running jobs may still grow by") func rule4() {
    let h = job("heavy")
    #expect(go(waiting: [h], reading: reading(35))["admit"] == ids([h]))
    let l = job("heavy")
    let d = go(waiting: [l], running: [run("light", ["footMB": nil])], reading: reading(35))
    #expect(d["admit"] == [])
    #expect(d["because"][k(l)] == "needs 1500 MB, room for 1238 MB")
    #expect(d["free"]["chargesMB"] == 400)
    #expect(go(waiting: [job("heavy")], running: [run("light", ["footMB": 400])], reading: reading(35))["admit"].array.count == 1)
    #expect(go(waiting: [job("heavy")], running: [run("light", ["footMB": 900])], reading: reading(35))["admit"].array.count == 1)
    let half = job("heavy")
    #expect(go(waiting: [half], running: [run("light", ["footMB": 150])], reading: reading(35))["because"][k(half)] == "needs 1500 MB, room for 1388 MB")
    let ls = [job("light"), job("light"), job("light")]
    #expect(go(waiting: ls, reading: reading(25))["admit"] == ids(Array(ls[0..<2])))
    let fallback: JSON = ["memory": ["totalBytes": .number(8 * 1073741824), "availableMB": 2910], "cpu": ["cores": 8], "disk": ["freeGB": 50]]
    let f = job("heavy")
    #expect(go(waiting: [f], running: [run("light", ["footMB": 400])], reading: fallback)["admit"] == ids([f]))
    let f2 = job("heavy")
    #expect(go(waiting: [f2], running: [run("light", ["footMB": 380])], reading: fallback)["because"][k(f2)] == "needs 1500 MB, room for 1497 MB")
    #expect(go(waiting: [job("light")], reading: fallback)["free"]["floorMB"] == 1393)
  }

  @Test("while the Mac swaps, heavy work gets no memory room; light work still fits, and a heavy job may run alone") func swapping() {
    var r = reading(80)
    r["memory"]["swapping"] = true
    let h = job("heavy"), l = job("light")
    let d = go(waiting: [h, l], running: [run("light", ["footMB": nil])], reading: r)
    #expect(d["because"][k(h)] == "needs 1500 MB, room for 0 MB, the Mac is swapping")
    #expect(d["blocked"][k(h)] == "queue")
    #expect(d["admit"] == ids([l]))
    let alone = job("heavy")
    #expect(go(waiting: [alone], reading: r)["because"][k(alone)].jsText.hasPrefix("alone: needs 1500 MB, room for 0 MB, the Mac is swapping"))
  }

  @Test("a running job that stops beating, stalls or passes the overdue line frees its slot; its standing says so") func released() {
    let stalled = run("heavy", ["quietS": 150])
    let b = job("bench")
    let d = go(waiting: [b], running: [stalled])
    #expect(d["admit"] == ids([b]))
    #expect(d["running"][k(stalled)] == ["state": "stalled", "counted": false, "forS": 150])
    #expect(Admit.standingText(d["running"][k(stalled)]) == "stalled 3m, slot freed")
    let over = run("heavy", ["startedAt": .number(NOW - 1_900_000)])
    let d2 = go(waiting: [job("bench")], running: [over])
    #expect(d2["admit"].array.count == 1)
    #expect(d2["running"][k(over)] == ["state": "overdue", "counted": false, "overS": 1300])
    #expect(Admit.standingText(d2["running"][k(over)]) == "overdue by 21m40s, slot freed")
    let stopped = run("heavy", ["heartbeat": .number(NOW - 30_000), "beatEvery": 2000])
    let d3 = go(waiting: [job("bench")], running: [stopped])
    #expect(d3["admit"].array.count == 1)
    #expect(Admit.standingText(d3["running"][k(stopped)]) == "no heartbeat for 30s, slot freed")
    let beating = run("heavy", ["heartbeat": .number(NOW - 13_000), "beatEvery": 2000])
    let b4 = job("bench")
    #expect(go(waiting: [b4], running: [beating])["because"][k(b4)] == "1 heavy job running, a bench runs alone")
    let late = run("heavy", ["startedAt": .number(NOW - 700_000)])
    let one = Limits.mergeLimits(defaults, ["queue": ["maxHeavy": 1]])
    let w = job("heavy")
    let d5 = Admit.decide(waiting: [w], running: [late], reading: reading(80), verdict: "go", estimates: EST, limits: one, now: NOW)
    #expect(d5["running"][k(late)] == ["state": "late", "counted": true, "overS": 100, "leftS": 1100])
    #expect(Admit.standingText(d5["running"][k(late)]) == "over its estimate by 1m40s")
    #expect(Admit.expectedWait(w, waiting: [w], running: [late], estimates: EST, decision: d5, now: NOW) == 1100)
    let gone = job("heavy", ["heartbeat": .number(NOW - 60_000), "beatEvery": 5000]), next = job("heavy")
    let d6 = go(waiting: [gone, next], running: [run("heavy")], reading: reading(30))
    #expect(d6["blocked"][k(gone)] == "stopped")
    #expect(d6["because"][k(gone)] == "its headroom run has not checked in for 1m00s")
    #expect(d6["because"][k(next)] != "behind an earlier heavy job")
  }

  @Test("rule 4: a job bigger than the room runs alone when nothing runs and the verdict is go") func rule4Alone() {
    let big = job("huge"), l = job("light")
    let d = go(waiting: [big, l])
    #expect(d["admit"] == ids([big]))
    #expect(d["because"][k(big)].jsText.hasPrefix("alone: needs 9000 MB"))
    #expect(d["because"][k(l)] == "a job too big to share is running alone")
    #expect(go(waiting: [job("huge")], running: [run("light")])["admit"] == [])
    #expect(go(waiting: [job("light"), job("huge")], reading: reading(20))["admit"].array.count == 1)
    let second = job("huge")
    let d2 = go(waiting: [job("light", ["priority": 1]), second], reading: reading(17))
    #expect(!d2["admit"].array.contains(second["id"]))
  }

  @Test("rule 5: Headroom jobs book up to overbookedPerCore jobs per core") func rule5() {
    let h = job("big")
    let d = go(waiting: [h], running: [run("big"), run("big"), run("big"), run("light")], reading: reading(90), limits: open)
    #expect(d["admit"] == [])
    #expect(d["because"][k(h)] == "needs 6 cores, Headroom jobs already book 19 of 24 (3 per core)")
    #expect(go(waiting: [job("big")], running: [run("big"), run("big"), run("big")], reading: reading(90), limits: open)["admit"].array.count == 1)
    let one = Limits.mergeLimits(defaults, ["light": ["overbookedPerCore": 1]])
    let h2 = job("big")
    #expect(go(waiting: [h2], running: [run("light"), run("light"), run("light")], limits: one)["because"][k(h2)] == "needs 6 cores, Headroom jobs already book 3 of 8 (1 per core)")
  }

  @Test("rule 6: disk above the stop floor") func rule6() {
    let j = job("disky"), b = job("big")
    let d = go(waiting: [j, b], reading: reading(60, 7))
    #expect(d["admit"] == [])
    #expect(d["because"][k(j)] == "stuck: needs 60000 MB disk, 2000 MB above the stop floor even after Headroom jobs end")
    #expect(d["blocked"][k(b)] == "stuck")
    let queued = job("disky"), r = run("disky")
    let d2 = go(waiting: [queued], running: [r], reading: reading(60, 64))
    #expect(d2["blocked"][k(queued)] == "mac")
    #expect(d2["need"][k(queued)] == ["resource": "disk", "needMB": 60000, "roomMB": 59000, "afterMB": 119000])
  }

  @Test("rule 7: a light verdict holds nothing that fits; too big for memory runs alone only while no Headroom job runs; disk still holds") func rule7() {
    let h = job("heavy"), l = job("light")
    #expect(go(waiting: [h, l], verdict: "light")["admit"] == ids([h, l]))
    let u = job("huge")
    let alone = go(waiting: [u], verdict: "light")
    #expect(alone["admit"] == ids([u]))
    #expect(re("^alone: needs \\d+ MB, room for \\d+ MB; nothing else of Headroom's running; may swap$").test(alone["because"][k(u)].jsText), "\(alone["because"][k(u)])")
    #expect(go(waiting: [job("huge")], running: [run("light")], verdict: "light")["admit"] == [])
    #expect(go(waiting: [job("huge")], verdict: "stop")["admit"] == [])
    #expect(go(waiting: [job("disky")], reading: reading(60, 7), verdict: "light")["admit"] == [])
  }

  @Test("rule 8: forced jobs skip 3 to 7") func rule8() {
    let f = job("big", ["force": true])
    let d = go(waiting: [f], running: [run("heavy"), run("heavy")], reading: reading(16, 6), verdict: "light")
    #expect(d["admit"] == ids([f]))
    #expect(d["because"][k(f)] == "forced")
  }

  @Test("unknown readings hold jobs") func unknownReadings() {
    let l = job("light")
    #expect(go(waiting: [l], reading: ["cpu": ["cores": 8], "disk": ["freeGB": 50]])["because"][k(l)] == "memory free unknown")
    #expect(go(waiting: [l], reading: ["memory": ["totalBytes": 8e9, "freePercent": 60], "cpu": ["cores": 8]])["because"][k(l)] == "disk free unknown")
  }

  @Test("expected wait") func expectedWait() {
    let r = run("heavy", ["startedAt": .number(NOW - 120_000)])
    let a = job("heavy"), b = job("heavy"), l = job("light")
    let waiting = [a, b, l]
    let running = [r, run("light", ["startedAt": .number(NOW - 30_000)])]
    let decision = Admit.decide(waiting: waiting, running: running, reading: reading(), verdict: "go", estimates: EST, limits: Limits.mergeLimits(defaults, ["queue": ["maxHeavy": 1, "maxLight": 1]]), now: NOW)
    func ew(_ j: JSON, _ d: JSON) -> Double? { Admit.expectedWait(j, waiting: waiting, running: running, estimates: EST, decision: d, now: NOW) }
    #expect(ew(a, decision) == 480)
    #expect(ew(b, decision) == Double(480 + 600))
    #expect(ew(l, decision) == 30)
    let held = Admit.decide(waiting: waiting, running: running, reading: reading(), verdict: "stop", estimates: EST, limits: defaults, now: NOW)
    #expect(ew(a, held) == nil)
  }

  @Test("expected wait: heavy jobs share, so the wait ends when enough room frees, not when all of them end") func expectedWaitShared() {
    let soon = run("heavy", ["startedAt": .number(NOW - 480_000)]), late = run("heavy", ["startedAt": .number(NOW - 120_000)])
    func ew(_ j: JSON, _ waiting: [JSON]) -> Double? {
      let d = Admit.decide(waiting: waiting, running: [soon, late], reading: reading(30), verdict: "go", estimates: EST, limits: open, now: NOW)
      return Admit.expectedWait(j, waiting: waiting, running: [soon, late], estimates: EST, decision: d, now: NOW)
    }
    let big = job("big"), next = job("big"), bench = job("bench")
    #expect(ew(big, [big]) == 120)
    #expect(ew(next, [big, next]) == 600)
    #expect(ew(bench, [bench]) == 480)
  }

  @Test("percentiles") func percentiles() {
    #expect(Estimate.percentile([1, 2, 3, 4, 5, 6, 7, 8, 9, 10], 90) == 9)
    #expect(Estimate.percentile([5, 1, 3], 90) == 5)
    #expect(Estimate.percentile([], 90) == nil)
    #expect(Estimate.median([3, 1, 2]) == 2)
    #expect(Estimate.median([4, 1, 3, 2]) == 2.5)
    #expect(Estimate.median([nil, 7]) == 7)
  }

  @Test("estimates: measured from the first successful run, with its basis") func estimatesMeasured() throws {
    let types = try Types.buildTypes()
    let t = types.list.first { $0.name == "test-suite" }!
    #expect(Estimate.estimateFor(t, []) == ["memMB": 1500, "cpu": 4, "minutes": 10, "diskMB": 400, "source": "guess", "runs": 0, "failed": 0, "basis": "guess"])
    #expect(Estimate.estimateFor(t, [], failed: 2)["basis"] == "guess (2 failed runs)")
    let one: [JSON] = [["durationS": 240, "peakMB": 900, "cpuS": 480, "diskPeakMB": 850, "diskPeakSwapMB": 300, "loadAvg": 0.5]]
    #expect(Estimate.estimateFor(t, one) == [
      "memMB": 900, "cpu": 2, "minutes": 4, "diskMB": 550, "source": "measured", "runs": 1, "failed": 0, "minS": nil, "maxS": nil, "load": nil, "diskGuessed": false, "basis": "1 run",
    ])
    let mixed: [JSON] = [["durationS": 60, "peakMB": 900, "cpuS": 60, "loadAvg": 0.8], ["durationS": 600, "peakMB": 1100, "cpuS": 600, "loadAvg": 4]]
    let m = Estimate.estimateFor(t, mixed)
    #expect(m["minutes"] == 1)
    #expect(m["memMB"] == 1100)
    #expect(m["diskMB"] == 400)
    #expect(m["basis"] == "2 runs, 1m00s to 10m00s, disk a guess")
    let loaded = Estimate.estimateFor(t, mixed.map { var r = $0; r["loadAvg"] = 3; return r })
    #expect(loaded["minutes"] == 5.5)
    #expect(loaded["basis"].jsText.contains("measured under load"))
    let five: [JSON] = [100, 200, 300, 400, 5000].map { (p: Double) -> JSON in ["durationS": 10, "peakMB": .number(p), "cpuS": 0, "diskPeakMB": .number(p), "loadAvg": 1] }
    #expect(Estimate.estimateFor(t, Array(five[0..<4]))["memMB"] == 400)
    #expect(Estimate.estimateFor(t, five)["memMB"] == 5000)
    let ten = (five + five).enumerated().map { (i, r) -> JSON in var x = r; x["peakMB"] = .number(Double(i + 1) * 100); return x }
    #expect(Estimate.estimateFor(t, ten)["memMB"] == 900)
    #expect(Estimate.estimateFor(t, five)["cpu"] == 1)
    let all = Estimate.estimates(types, ["test-suite": ["projects": ["code": ["ok": .array(one), "failed": 1]]], "rust-build": ["projects": ["code": ["ok": [], "failed": 3]]]])
    #expect(Estimate.estimateOf(all, "test-suite", "code")["source"] == "measured")
    #expect(Estimate.estimateOf(all, "test-suite", "code")["failed"] == 1)
    #expect(Estimate.estimateOf(all, "rust-build", "code")["basis"] == "guess (3 failed runs)")
    #expect(Estimate.estimateOf(all, "other", "code")["memMB"] == 500)
    #expect(Estimate.estimateOf(all, "test-suite", "code")["heavy"] == true)
  }

  @Test("estimates: per type and project; another project gets the guess, not those runs") func estimatesPerProject() throws {
    let types = try Types.buildTypes()
    func r(_ durationS: Double, _ peakMB: Double) -> JSON { ["durationS": .number(durationS), "peakMB": .number(peakMB), "cpuS": .number(durationS), "diskPeakMB": 50, "loadAvg": 0.5] }
    let all = Estimate.estimates(types, [
      "test-suite": ["projects": ["tiny": ["ok": [r(11, 200)], "n": 1, "failed": 0], "shop": ["ok": [r(600, 1400), r(620, 1500)], "n": 2, "failed": 2]]],
      "rust-build": ["projects": ["app": ["ok": [], "n": 0, "failed": 1]]],
    ])
    let tiny = Estimate.estimateOf(all, "test-suite", "tiny"), big = Estimate.estimateOf(all, "test-suite", "shop")
    #expect(tiny["source"] == "measured")
    #expect(jsRound(tiny["minutes"].jsNum * 60) == 11)
    #expect(tiny["basis"] == "1 run")
    #expect(big["source"] == "measured")
    #expect(jsRound(big["minutes"].jsNum * 60) == 610)
    #expect(big["failed"] == 2)
    let other = Estimate.estimateOf(all, "test-suite", "headroom")
    #expect(other["source"] == "guess")
    #expect(other["minutes"] == 10)
    #expect(other["memMB"] == 1500)
    #expect(other["basis"] == "guess (no runs in headroom yet; 3 runs elsewhere)")
    #expect(Estimate.estimateOf(all, "rust-build", "app")["basis"] == "guess (1 failed run)")
    #expect(Estimate.estimateOf(all, "rust-build", "web")["basis"] == "guess")
    #expect(Estimate.estimateOf(all, "test-suite", nil)["basis"] == "guess (no runs in this project yet; 3 runs elsewhere)")
    let scaled = Estimate.adjust(all, 2)
    #expect(Estimate.estimateOf(scaled, "test-suite", "headroom")["minutes"] == 20)
    #expect(Estimate.estimateOf(scaled, "test-suite", "tiny")["factor"] == 2)
    let slow = job("heavy", ["type": "test-suite", "project": "shop", "startedAt": .number(NOW - 60_000)])
    var fast = slow
    fast["project"] = "tiny"
    #expect(jsRound(Admit.remaining(slow, all, NOW)) == 550)
    #expect(Admit.remaining(fast, all, NOW) == 0)
  }

  @Test("estimates: per command shape within type and project, else the project, else the type") func estimatesPerShape() throws {
    let types = try Types.buildTypes()
    func r(_ durationS: Double, _ peakMB: Double = 300) -> JSON { ["durationS": .number(durationS), "peakMB": .number(peakMB), "cpuS": .number(durationS), "diskPeakMB": 50, "loadAvg": 0.5] }
    let test = [r(48, 900), r(60), r(91), r(70)], build = [r(12), r(9)]
    let all = Estimate.estimates(types, [
      "other": ["projects": [
        "native": ["ok": .array(test + build), "n": 6, "failed": 2, "shapes": ["swift test": ["ok": .array(test), "n": 4, "failed": 1], "swift build": ["ok": .array(build), "n": 2, "failed": 0], "sh x.sh": ["ok": [], "n": 0, "failed": 1]]],
        "": ["ok": [r(30)], "n": 1, "failed": 0, "shapes": ["make": ["ok": [r(30)], "n": 1, "failed": 0]]],
      ]],
    ])
    let swiftTest = Estimate.estimateOf(all, "other", "native", shape: "swift test")
    #expect(swiftTest["basis"] == "4 runs of swift test in native, 48s to 1m31s")
    #expect(jsRound(swiftTest["minutes"].jsNum * 60) == 65)
    #expect(swiftTest["memMB"] == 900)
    #expect(swiftTest["failed"] == 1)
    #expect(swiftTest["shape"] == "swift test")
    var want: JSON = ["heavy": false]
    for (k, v) in Estimate.estimateFor(types.other, test, failed: 1, of: "swift test in native").entries { want[k] = v }
    want["project"] = "native"
    want["shape"] = "swift test"
    want["elsewhere"] = 3
    #expect(swiftTest == want)
    #expect(Estimate.estimateOf(all, "other", "native", shape: "swift build")["basis"] == "2 runs of swift build in native, 9s to 12s")
    let project = Estimate.estimateOf(all, "other", "native")
    #expect(project["basis"] == "6 runs, 9s to 1m31s")
    #expect(Estimate.estimateOf(all, "other", "native", shape: "sh x.sh") == project)
    #expect(Estimate.estimateOf(all, "other", "native", shape: "npm test") == project)
    #expect(Estimate.estimateOf(all, "other", nil, shape: "make")["basis"] == "1 run of make")
    #expect(Estimate.estimateOf(all, "other", "web", shape: "swift test")["basis"] == "guess (no runs in web yet; 7 runs elsewhere)")
    #expect(Estimate.estimateOf(all, "xcode", "native", shape: "swift test")["basis"] == "guess")
    let scaled = Estimate.adjust(all, 2)
    #expect(Estimate.estimateOf(scaled, "other", "native", shape: "swift test")["usualMinutes"] == swiftTest["minutes"])
    let started: JSON = ["id": 1, "type": "other", "project": "native", "startedAt": .number(NOW - 5_000)]
    var shaped = started
    shaped["shape"] = "swift test"
    #expect(jsRound(Admit.remaining(shaped, all, NOW)) == 60)
    #expect(jsRound(Admit.remaining(started, all, NOW)) == jsRound(project["minutes"].jsNum * 60 - 5))
    #expect(Admit.estOf(all, shaped)["basis"] == swiftTest["basis"])
  }

  @Test("forecasts scale with the load, capped at 5x") func forecasts() {
    let e: JSON = ["minutes": 4, "source": "measured"]
    #expect(Estimate.slowdown(["cpu": ["cores": 8, "load": [24, 10, 8]]]) == 3)
    #expect(Estimate.slowdown(["cpu": ["cores": 8, "load": [4, 10, 8]]]) == 1)
    #expect(Estimate.slowdown(["cpu": ["cores": 8, "load": [80, 10, 8]]]) == 5)
    #expect(Estimate.slowdown(nil) == 1)
    let a = Estimate.adjust(["x": e], 3)["x"]
    #expect(a["minutes"] == 12)
    #expect(Estimate.forecast(a) == "about 12m00s (usual 4m00s, Mac 3.0x overbooked)")
    #expect(Estimate.adjust(Estimate.adjust(["x": e], 3), 2)["x"]["minutes"] == 8)
    #expect(Estimate.forecast(Estimate.adjust(["x": e], 1)["x"]) == "about 4m00s")
  }

  @Test("starvation: a heavy job kept waiting by the queue holds later light jobs") func starvation() {
    let patient = job("big", ["queueWaitedS": 400]), l = job("light")
    let d = go(waiting: [patient, l], running: [run("heavy")], reading: reading(42))
    #expect(d["admit"] == [])
    #expect(d["because"][k(l)] == "a heavy big job has waited 7m for its turn, later light jobs let it go first")
    #expect(d["blocked"][k(l)] == "queue")
    let early = job("light", ["priority": 1])
    #expect(go(waiting: [patient, early], running: [run("heavy")], reading: reading(42))["admit"] == ids([early]))
    let fresh = job("big", ["queueWaitedS": 100]), l2 = job("light")
    #expect(go(waiting: [fresh, l2], running: [run("heavy")], reading: reading(42))["admit"] == ids([l2]))
    let held = job("big", ["queueWaitedS": 900]), l3 = job("light")
    #expect(go(waiting: [held, l3], verdict: "light")["admit"] == ids([held, l3]))
  }

  func healthy(_ freeGB: Double = 50) -> JSON {
    [
      "memory": ["totalBytes": 8589934592, "freePercent": 60, "availableMB": 4915, "pressureLevel": 1, "swapUsedMB": 100, "swapTotalMB": 1024],
      "cpu": ["cores": 8, "load": [2, 2, 2], "perCore": 0.25],
      "disk": ["freeGB": .number(freeGB)],
      "battery": ["present": false],
      "thermal": ["speedLimit": nil],
      "network": ["defaultRoute": true],
      "processes": [:],
    ]
  }

  @Test("trend: steady disk stays go") func trendSteady() {
    let history: [JSON] = [["at": .number(NOW - 9 * minute), "freeGB": 50.4], ["at": .number(NOW - 5 * minute), "freeGB": 50.2]]
    #expect(Verdict.judge(healthy(50), defaults, history: history, now: NOW) == ["verdict": "go", "reasons": []])
    #expect(Verdict.judge(healthy(50), defaults, history: [["at": .number(NOW - 20 * minute), "freeGB": 60]], now: NOW)["verdict"] == "go")
  }

  @Test("trend: falling disk is light") func trendFalling() {
    let history: [JSON] = [["at": .number(NOW - 9 * minute), "freeGB": 51.5], ["at": .number(NOW - 4 * minute), "freeGB": 51]]
    #expect(Verdict.judge(healthy(50), defaults, history: history, now: NOW) == ["verdict": "light", "reasons": ["disk fell 1.5 GB in 10 min"]])
  }

  @Test("trend: a fall that reaches the floor soon is stop") func trendStop() {
    let history: [JSON] = [["at": .number(NOW - 5 * minute), "freeGB": 25]]
    #expect(Verdict.judge(healthy(17), defaults, history: history, now: NOW) == ["verdict": "stop", "reasons": ["disk fell 8 GB in 10 min, 5 GB floor in 8 min at this rate"]])
    #expect(Verdict.diskFall(17, history, now: NOW) == ["gb": 8, "minutes": 5])
    #expect(Verdict.diskFall(nil, history, now: NOW) == nil)
  }

  @Test("cpu overload rules") func cpuOverload() {
    func cpu(_ load: [Double]) -> JSON {
      var r = healthy()
      r["cpu"] = ["cores": 8, "load": JSON(load), "perCore": .number(jsRound(load[0] / 8 * 100) / 100)]
      return r
    }
    #expect(Verdict.judge(cpu([24, 10, 8]), defaults) == ["verdict": "light", "reasons": ["load 24 on 8 cores"]])
    #expect(Verdict.judge(cpu([56, 20, 10]), defaults) == [
      "verdict": "light", "reasons": ["cpu overbooked 7.0x (load 56 on 8 cores): runs will be several times slower, expect timeouts and false test failures"],
    ])
    #expect(Verdict.judge(cpu([10, 36.8, 20]), defaults) == ["verdict": "light", "reasons": ["cpu overbooked 4.6x for 5 minutes: anything started now will crawl", "load 10 on 8 cores"]])
    #expect(Verdict.judge(cpu([60, 30, 30]), defaults)["verdict"] == "light")
    #expect(Verdict.judge(cpu([2, 40, 2]), Limits.mergeLimits(defaults, ["light": ["load5PerCore": 6]]))["verdict"] == "go")
  }

  @Test("spinning processes are a note that leaves the verdict alone") func spinning() {
    var two = healthy(), zero = healthy()
    two["leftovers"] = ["spinningCount": 2]
    zero["leftovers"] = ["spinningCount": 0]
    #expect(Verdict.judge(two, defaults) == ["verdict": "go", "reasons": ["note: 2 processes spinning for over 10 min (headroom procs)"]])
    #expect(Verdict.judge(zero, defaults) == ["verdict": "go", "reasons": []])
  }

  @Test("battery: a job runs only if minutes left cover it plus the stop floor") func battery() {
    func bat(_ m: Double) -> JSON { var r = reading(); r["battery"] = ["present": true, "state": "discharging", "percent": 38, "minutesRemaining": .number(m)]; return r }
    let a = job("heavy")
    #expect(go(waiting: [a], reading: bat(60))["admit"] == ids([a]))
    let b = job("heavy")
    let d = go(waiting: [b], reading: bat(35))
    #expect(d["admit"] == [])
    #expect(d["because"][k(b)] == "battery 35 min left, needs 10 + 30 min floor")
    #expect(d["blocked"][k(b)] == "mac")
    let c = job("heavy", ["force": true])
    #expect(go(waiting: [c], reading: bat(35))["admit"] == ids([c]))
  }

  @Test("battery hold setting: heavy jobs wait below the chosen percent, light jobs do not") func batteryHold() {
    let limits = Limits.mergeLimits(defaults, ["hold": ["batteryPercent": 40]])
    var r = reading()
    r["battery"] = ["present": true, "state": "discharging", "percent": 35, "minutesRemaining": 300]
    let h = job("heavy"), l = job("light")
    let d = Admit.decide(waiting: [h, l], running: [], reading: r, verdict: "go", estimates: EST, limits: limits, now: NOW)
    #expect(d["admit"] == ids([l]))
    #expect(d["because"][k(h)] == "battery 35%, heavy work held below 40% (your setting)")
    #expect(go(waiting: [job("heavy")], reading: r)["admit"].array.count == 1)
  }

  @Test("incident 944: a stuck heavy job at the head lets later jobs that fit start; with nothing of Headroom running it runs alone") func incident944Stuck() {
    let xcode = job("big", ["queueWaitedS": 3110]), l = job("light"), h = job("heavy")
    let r = run("light")
    let d = go(waiting: [xcode, l, h], running: [r], reading: reading(40), verdict: "light")
    #expect(d["admit"] == ids([l, h]))
    #expect(d["blocked"][k(xcode)] == "stuck")
    #expect(re("^stuck: needs 2500 MB, room for \\d+ MB even after Headroom jobs end$").test(d["because"][k(xcode)].jsText))
    #expect(d["need"][k(xcode)]["resource"] == "memory")
    #expect(Admit.expectedWait(xcode, waiting: [xcode, l, h], running: [r], estimates: EST, decision: d, now: NOW) == nil)
    let idle = go(waiting: [xcode, l, h], reading: reading(40), verdict: "light")
    #expect(idle["admit"] == ids([xcode]))
    #expect(idle["because"][k(xcode)] == "alone: needs 2500 MB, room for 2048 MB; nothing else of Headroom's running; may swap")
    #expect(idle["because"][k(l)] == "a job too big to share is running alone")
  }

  @Test("incident 944: a stuck job sets no starvation; a merely queued one still does") func incident944Starvation() {
    let stuck = job("big", ["queueWaitedS": 900]), l = job("light")
    #expect(go(waiting: [stuck, l], running: [run("light")], reading: reading(40))["admit"] == ids([l]))
    let queued = job("big", ["queueWaitedS": 900]), l2 = job("light"), h2 = job("heavy")
    let d = go(waiting: [queued, l2, h2], running: [run("light")], reading: reading(42))
    #expect(d["blocked"][k(queued)] == "queue")
    #expect(d["admit"] == [])
    #expect(d["because"][k(l2)].jsText.hasPrefix("a heavy big job has waited 15m for its turn"))
    #expect(d["because"][k(h2)] == "behind an earlier heavy job")
    let ramp = run("light", ["startedAt": .number(NOW - 10_000), "footMB": nil])
    let q2 = job("big", ["queueWaitedS": 900])
    #expect(go(waiting: [q2], running: [ramp], reading: reading(46))["blocked"][k(q2)] == "queue")
  }

  @Test("memory holders: top 3 outside Headroom jobs, with the owning session when known") func memoryHolders() {
    let rows: [JSON] = [
      ["pid": 10, "ppid": 1, "rssMB": 300, "name": "claude"],
      ["pid": 11, "ppid": 10, "rssMB": 20, "name": "zsh"],
      ["pid": 12, "ppid": 11, "rssMB": 30, "name": "node"],
      ["pid": 13, "ppid": 12, "rssMB": 1800, "name": "swift-frontend"],
      ["pid": 14, "ppid": 11, "rssMB": 900, "name": "node"],
    ]
    let groups: [JSON] = [["name": "swift-frontend", "mb": 1800], ["name": "Simulator", "mb": 1400], ["name": "node", "mb": 1300], ["name": "claude", "mb": 300]]
    let sessions: [JSON] = [["sid": "abcdef1234567890", "ppids": [10], "project": "ios", "lastT": 1]]
    let list = Holders.memHolders(groups: groups, rows: rows, jobs: [["pid": 12, "childPid": 13]], sessions: sessions)
    #expect(list == [
      ["name": "Simulator", "mb": 1400, "session": nil, "project": nil],
      ["name": "node", "mb": 900, "session": "abcdef12", "project": "ios"],
      ["name": "node", "mb": 370, "session": nil, "project": nil],
    ])
    #expect(Holders.memHolders(groups: groups, rows: rows, jobs: [], sessions: [])[0] == ["name": "swift-frontend", "mb": 1800, "session": nil, "project": nil])
  }
}
