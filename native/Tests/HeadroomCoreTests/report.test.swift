import Foundation
import Testing
@testable import HeadroomCore

@Suite struct ReportTests {
  let defaults = Limits.defaults
  let ROW: JSON = [
    "type": "test-suite", "durationS": 370, "estMinutes": 4, "estBasis": "3 runs, 3m50s to 4m20s", "loadAvg": 3, "peakMB": 1400, "estMemMB": 1200, "coresUsed": 4.2,
    "waitedS": 12, "exitCode": 1, "signal": nil, "diskPeakMB": 850, "diskPeakSwapMB": 300, "tmpLeftMB": 310, "tmpFiles": 12, "tmpAtLeast": false, "tmpState": "removed",
    "tmpPath": "/s/tmp/job-1", "cwdGrewMB": 12, "watchGrew": ["bench": nil], "quietMaxS": 0, "leftProcs": nil,
  ]

  func row(_ patch: JSON) -> JSON {
    var r = ROW
    for (k, v) in patch.entries { r[k] = v }
    return r
  }

  func ctx(_ freeGB: JSON) -> JSON { ["freeGB": freeGB, "limits": defaults] }

  @Test("end-of-run lines from a fixture row") func endOfRunLines() {
    let lines = Report.endLines(ROW, ctx(40))
    #expect(lines == [
      "headroom: test-suite took 6m10s (usual 4m00s; Mac 3.0x overbooked), peak 1.4 GB, 4.2 cores, waited 12s, exit 1",
      "headroom: disk peak 850 MB (whole Mac; 300 MB of it swap growth), left 310 MB in 12 temp files (removed), folder grew 12 MB, bench not measured (folder too large to size quickly)",
      "headroom: attention: peak memory 1.4 GB above the 1.2 GB estimate",
    ])
    let calm = Report.endLines(row(["exitCode": 0, "loadAvg": 0.5, "peakMB": 100, "tmpFiles": 0, "tmpLeftMB": 0, "watchGrew": nil, "cwdGrewMB": -3, "diskPeakSwapMB": 0]), ctx(40))
    #expect(calm == [
      "headroom: test-suite took 6m10s (usual 4m00s), peak 100 MB, 4.2 cores, waited 12s",
      "headroom: disk peak 850 MB (whole Mac), left nothing in temp (removed), folder shrank 3 MB",
    ])
    for l in lines { #expect(l.hasPrefix("headroom: ")) }
    let bad = Report.endLines(row([
      "durationS": 3000, "signal": "SIGKILL", "exitCode": 137, "quietMaxS": 200, "tmpState": "kept, still in use", "tmpAtLeast": true,
      "leftProcs": [["pid": 123, "name": "node"], ["pid": 456, "name": "sleep"]],
    ]), ctx(4.2))
    #expect(bad.count == 3)
    #expect(bad[0].hasSuffix("exit 137 (SIGKILL)"))
    #expect(bad[1].contains("left at least 310 MB in 12 temp files, kept while its processes run and 24h after, at /s/tmp/job-1,"))
    #expect(bad[2] == "headroom: attention: free disk now 4.2 GB, under the 5 GB stop limit; ran 4x longer than usual (50m, usual 12m): it may be stuck in a loop; "
      + "peak memory 1.4 GB above the 1.2 GB estimate; looked stalled for 3m; this command left 2 processes running: node (pid 123), sleep (pid 456) (Headroom leaves them alone; headroom board lists them); "
      + "temp folder kept on disk: /s/tmp/job-1 (headroom residue --clean-headroom-tmp removes it once nothing uses it); ended by signal SIGKILL, not sent by Headroom")
    let kept = Report.endLines(row(["exitCode": 0, "tmpState": "kept", "tmpFiles": 1, "tmpLeftMB": 3, "tmpPath": "/t/headroom/j7-abc"]), ctx(40))
    #expect(kept[1].contains(", left 3 MB in 1 temp file, kept 24h at /t/headroom/j7-abc,"))
    #expect(!kept.joined(separator: "\n").contains("temp folder kept"))
    #expect(Report.warnings(row(["signal": "SIGTERM", "stoppedBy": "SIGTERM"]), ["limits": defaults]).last == "ended by signal SIGTERM after SIGTERM reached headroom run")
    #expect(Report.warnings(row(["durationS": 600, "loadAvg": 1, "peakMB": 1]), ctx(12)) == ["free disk now 12 GB, under the 15 GB light limit", "took 2.5x its usual time"])
    #expect(Report.warnings(row(["durationS": 600, "loadAvg": 1, "peakMB": 1, "estBasis": "guess"]), ctx(40)) == [])
    let last = Report.lastText([row(["id": 7, "status": "done", "project": "Headroom", "endedAt": "2026-12-09T10:00:00.000Z", "measureMs": ["duBefore": 40, "duAfter": 50, "walk": 1]])])
    #expect(last.hasPrefix("#7 test-suite  Headroom"))
  }

  @Test("overdue: 3x the load-adjusted usual time and at least 5 minutes") func overdue() {
    let q = defaults["queue"]
    #expect(Report.overdueOf(700, 240, false, q)["overdue"] == false)
    #expect(Report.overdueOf(730, 240, false, q)["overdue"] == true)
    #expect(Report.overdueOf(200, 60, false, q)["overdue"] == false)
    #expect(Report.overdueOf(7440, 240, true, q)["overdue"] == true)
    #expect(Report.overdueText(Report.overdueOf(720.5, 240, false, q)) == "running 3x longer than usual (12m, usual 4m): it may be stuck in a loop")
    #expect(Report.overdueText(Report.overdueOf(7440, 240, true, q)).contains("(2h, usual 4m; usual is a guess)"))
  }

  @Test("disk effect of an estimate") func diskEffect() {
    #expect(Report.diskEffect(21.7, 400, defaults) == ["nowGB": 21.7, "atPeakGB": 21.3, "crosses": nil, "limitGB": nil])
    #expect(Report.diskEffect(15.2, 400, defaults) == ["nowGB": 15.2, "atPeakGB": 14.8, "crosses": "light", "limitGB": 15])
    #expect(Report.diskEffect(8, 5000, defaults)["crosses"] == "stop")
    #expect(Report.diskEffect(nil, 5000, defaults)["atPeakGB"] == nil)
  }

  let PS = """
      PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM
        1     0     1  3-02:00:00  90:00.00   1.0  20480 /sbin/launchd
      500     1   500    02:04:10 119:00.00  99.0 204800 /Users/me/.nvm/versions/node/v24/bin/node
      501   500   500    02:04:09 118:30.00  98.0 102400 node
      600   700   600       45:00   0:01.00   0.0   2048 /bin/zsh
      601   600   600       00:05   0:00.00   0.0    512 /bin/sleep
      602   600   600       00:03   0:00.00   0.0    512 sleep
      610   700   610    01:10:00   0:00.50   0.0   2048 -zsh
      611   610   610       00:02   0:00.00   0.0    512 /bin/sleep
      700     1   700  1-00:00:00   0:10.00   0.0   4096 /Applications/Some App.app/Contents/MacOS/Some App
      800   700   800    05:00:00   0:20.00   0.1  51200 cargo
      900     1   900    09:00:00   0:20.00   0.1  51200 postgres

    """

  @Test("ps parsing: clock formats and leftovers") func psParsing() {
    #expect(Procs.parseClock("00:05") == 5)
    #expect(Procs.parseClock("45:00") == 2700)
    #expect(Procs.parseClock("02:04:10") == 7450)
    #expect(Procs.parseClock("3-02:00:00") == 266400)
    #expect(Procs.parseClock("119:00.00") == 7140)
    #expect(Procs.parseClock("-") == nil)
    let rows = Procs.parseProcs(PS)
    #expect(rows.count == 11)
    #expect(rows.first { $0["pid"] == 700 } == ["pid": 700, "ppid": 1, "pgid": 700, "ageS": 86400, "cpuS": 10, "pcpu": 0, "rssMB": 4, "name": "Some App"])
    let d = Procs.leftovers(rows)
    #expect(d["summary"] == "2 spinning (1.9 cores), 2 waiting loops, oldest 2h04m")
    #expect(d["spinning"].array.map { [$0["pid"], $0["name"], $0["mb"]] as JSON } == [[500, "node", 200], [501, "node", 100]])
    #expect(d["loops"] == [["pid": 610, "name": "-zsh", "ageS": 4200, "sleeps": 1], ["pid": 600, "name": "zsh", "ageS": 2700, "sleeps": 2]])
    #expect(d["longLived"].array.map { [$0["pid"], $0["name"]] as JSON } == [[800, "cargo"], [501, "node"], [610, "zsh"], [600, "zsh"]])
    let text = Procs.procsText(d)
    #expect(text.hasPrefix("2 spinning"))
    #expect(!re("\\/Users|\\.nvm|Applications").test(text))
    #expect(Procs.leftovers([])["summary"] == "0 spinning (0.0 cores), 0 waiting loops")
  }

  @Test("agents: sessions and what they started, grouped by name, with Headroom jobs and wait loops") func agents() {
    let rows = Procs.parseProcs(Cases.AGENT_PS)
    let list = Procs.agents(rows, Cases.AGENT_JOBS)
    #expect(list.map { [$0["kind"], $0["pid"], $0["idle"]] as JSON } == [["claude", 1000, false], ["codex", 3000, false], ["claude", 2000, true]])
    let c = list[0], x = list[1], idle = list[2]
    var bare = c
    bare.remove("groups")
    #expect(bare == [
      "kind": "claude", "pid": 1000, "ageS": 57600, "mb": 250, "cpu": 1.5, "idle": false,
      "totals": ["procs": 11, "mb": 646, "cpu": 247], "loops": ["count": 2, "shell": "zsh", "oldestS": 10800, "mb": 4], "spinning": 1, "commands": [], "recent": [],
      "session": nil, "title": nil, "project": nil, "ended": false, "waiting": nil, "subagents": [],
    ])
    #expect(c["groups"] == [
      ["name": "node", "count": 3, "mb": 170, "cpu": 149, "oldestS": 7200],
      ["name": "npm", "count": 3, "mb": 470, "cpu": 98, "oldestS": 240, "headroom": ["jobId": 7, "type": "test-suite", "label": nil, "state": "running"]],
      ["name": "node", "count": 1, "mb": 40, "cpu": 0, "oldestS": 60, "headroom": ["jobId": 8, "type": "rust-build", "label": nil, "state": "waiting"]],
      ["name": "zsh", "count": 1, "mb": 2, "cpu": 0, "oldestS": 7200],
    ])
    #expect([x["mb"], x["cpu"], x["totals"]] as JSON == [80, 0.7, ["procs": 3, "mb": 502, "cpu": 230]])
    #expect(x["groups"].array.map { [$0["name"], $0["count"]] as JSON } == [["rustc", 1], ["cargo", 1], ["bash", 1]])
    #expect([idle["totals"], idle["groups"], idle["loops"]["count"], idle["spinning"]] as JSON == [["procs": 0, "mb": 0, "cpu": 0], [], 0, 0])
    let kept = Procs.agentProcs(rows)
    let gone: [JSON] = kept.map { $0["pid"] }.filter { $0 == 900 || $0 == 5000 }
    #expect(gone.isEmpty)
    #expect(kept.count == rows.count - 2)
    #expect(Procs.agents(kept, Cases.AGENT_JOBS) == list)
    #expect(Procs.agents(rows).first { $0["pid"] == 1000 }?["totals"]["procs"] == 12)
    var withAgents = Procs.leftovers(rows)
    withAgents["agents"] = .array(list)
    let text = Procs.procsText(withAgents)
    #expect(re("^agents \\(", "m").test(text))
    #expect(re("^ {2}claude \\(pid 1000\\) {2}16h old, 250 MB; 11 processes, 646 MB, 247% CPU, 1 spinning$", "m").test(text))
    #expect(re("^ {4}zsh\\+sleep x2 waiting loops, oldest 3h$", "m").test(text))
    #expect(re("^ {4}npm x3 {2}headroom: test-suite \\(job 7, running\\) {2}470 MB, 98% CPU, oldest 4m$", "m").test(text))
    #expect(re("^ {2}claude \\(pid 2000\\) {2}1h old, 100 MB, idle$", "m").test(text))
    #expect(!re("\\/Users|\\/opt|secret|token|\\.nvm").test(text + JSON.array(list).stringify() + JSON.array(kept).stringify()))
  }

  @Test("processes a job leaves alive") func leftAlive() {
    let ps = """
  PID  PPID  PGID    RSS      TIME COMM
  100     1   100  10240   0:02.00 /usr/bin/node
  101     1   100  20480   0:01.00 /bin/sleep
  300     1   300   2048   0:00.25 /Users/me/My Tools/helper
  400     1   400   2048   0:00.25 other

"""
    #expect(Run.stillAlive(ps, 100, Run.Members(set: [101, 300])) == [["pid": 101, "name": "sleep"], ["pid": 300, "name": "helper"]])
    #expect(Run.stillAlive(ps, 100, Run.Members(set: [300])) == [["pid": 300, "name": "helper"]])
    #expect(Run.stillAlive(ps + "  500   300   500   2048   0:00.25 grandchild\n", 100, Run.Members(set: [300])) == [["pid": 300, "name": "helper"], ["pid": 500, "name": "grandchild"]])
    #expect(Run.stillAlive(ps, 999) == [])
  }

  @Test("stall: under 1 CPU second over the window") func stall() {
    var s: [JSON] = [["t": 0, "cpuS": 0], ["t": 2000, "cpuS": 5]]
    for t in stride(from: 4000.0, through: 130000, by: 2000) { s.append(["t": .number(t), "cpuS": .number(5 + t / 1e6)]) }
    #expect(Measure.quietFor(s) == 128)
    let more: [JSON] = s + [["t": 132000, "cpuS": 7]]
    #expect(Measure.quietFor(more) == 0)
    let two: [JSON] = [["t": 0, "cpuS": 0], ["t": 60000, "cpuS": 0.5]]
    #expect(Measure.quietFor(two) == 60)
    #expect(Measure.quietFor([]) == 0)
  }

  @Test("swap file sizes and the capped walk") func swapWalk() throws {
    let dir = NSTemporaryDirectory() + "headroom-measure-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: dir) }
    try mkdirp(dir + "/vm")
    try Data(count: 1_000_000).write(to: URL(fileURLWithPath: dir + "/vm/swapfile0"))
    try Data(count: 500_000).write(to: URL(fileURLWithPath: dir + "/vm/swapfile1"))
    #expect(Measure.swapMB(dir + "/vm") == 2)
    #expect(Measure.swapMB(dir + "/missing") == .null)
    try mkdirp(dir + "/w/a/b")
    for i in 0..<30 { try Data(count: 100_000).write(to: URL(fileURLWithPath: dir + "/w/a/b/f\(i)")) }
    var w = Measure.walk(dir + "/w")
    w["ms"] = 0
    let want: JSON = ["mb": 3, "files": 30, "atLeast": false, "ms": 0]
    #expect(w == want)
    let capped = Measure.walk(dir + "/w", maxEntries: 10)
    #expect(capped["atLeast"] == true)
    #expect(capped["files"].jsNum < 30)
  }

}
