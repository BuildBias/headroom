import Foundation
import Testing
@testable import HeadroomCore

@Suite struct ProcsTests {
  let NAMED = #"[{"kind":"claude","pid":4000,"ageS":18000,"mb":200,"cpu":2,"idle":false,"totals":{"procs":10,"mb":449,"cpu":108},"session":null,"title":null,"project":null,"ended":false,"waiting":null,"commands":[{"name":"Watch the build log","ageS":120,"count":2,"mb":12,"cpu":5,"procs":[{"name":"zsh","count":1},{"name":"tail","count":1}],"headroom":null,"agentId":null,"loop":false},{"name":"Run the tests through Headroom","ageS":60,"count":3,"mb":342,"cpu":91,"procs":[{"name":"zsh","count":1},{"name":"node","count":1},{"name":"npm","count":1}],"headroom":{"jobId":9,"type":"test-suite","label":"Run the tests","state":"running"},"agentId":null,"loop":false},{"name":"Turn load-test staging off and check that it \"really\" stopped, then report back…","ageS":35,"count":3,"mb":43,"cpu":12,"procs":[{"name":"zsh","count":1},{"name":"node","count":1},{"name":"sleep","count":1}],"headroom":null,"agentId":null,"loop":false}],"recent":[],"subagents":[],"groups":[{"name":"python3","count":1,"mb":50,"cpu":0,"oldestS":3600},{"name":"zsh","count":1,"mb":2,"cpu":0,"oldestS":3600}],"loops":{"count":0,"shell":null,"oldestS":null,"mb":0},"spinning":0},{"kind":"claude","pid":6000,"ageS":600,"mb":100,"cpu":1,"idle":false,"totals":{"procs":1,"mb":2,"cpu":0},"session":null,"title":null,"project":null,"ended":false,"waiting":null,"commands":[],"recent":[],"subagents":[],"groups":[{"name":"zsh","count":1,"mb":2,"cpu":0,"oldestS":31}],"loops":{"count":0,"shell":null,"oldestS":null,"mb":0},"spinning":0}]"#
  let NAMEDTEXT = #""0 spinning (0.0 cores), 1 waiting loop, oldest 35s\nspinning (alive over 10 min, CPU time at least 80% of age: a full core the whole time):\n  none\nwaiting loops (shells with a sleep child; a pile of these means forgotten wait loops):\n  node (pid 4201)  1 sleep, running 35s\nlong-lived node, cargo, rustc, postgres and shells (parent not launchd):\n  zsh (pid 4400)  1h00m old, 2 MB\n  zsh (pid 4100)  2m00s old, 2 MB\n  zsh (pid 4300)  1m00s old, 2 MB\n  node (pid 4301)  1m00s old, 40 MB\n  zsh (pid 4200)  35s old, 2 MB\n  node (pid 4201)  35s old, 40 MB\n  zsh (pid 6100)  31s old, 2 MB\nagents (Claude Code and Codex sessions, titled when the session has a title; their running commands by the name the agent gave them, subagents and what they run, other processes by name only):\n  claude (pid 4000)  5h old, 200 MB; 10 processes, 449 MB, 108% CPU\n    \"Watch the build log\"  not through Headroom  running 2m, 12 MB, 5% CPU (zsh tail)\n    \"Run the tests through Headroom\"  headroom: test-suite (job 9, running)  running 1m, 342 MB, 91% CPU (zsh node npm)\n    \"Turn load-test staging off and check that it \"really\" stopped, then report back…\"  not through Headroom  running 35s, 43 MB, 12% CPU (zsh node sleep)\n    python3  50 MB, 0% CPU, oldest 1h\n    zsh  2 MB, 0% CPU, oldest 1h\n  claude (pid 6000)  10m old, 100 MB; 1 process, 2 MB, 0% CPU\n    zsh  2 MB, 0% CPU, oldest 31s\nHeadroom only reports these; it stops nothing.""#
  let LINES = #"["claude 4000: 3 commands running, 0 subagents","claude 6000: 0 commands running, 0 subagents"]"#
  let AGENT = #"[{"kind":"claude","pid":1000,"ageS":57600,"mb":250,"cpu":1.5,"idle":false,"totals":{"procs":11,"mb":646,"cpu":247},"session":null,"title":null,"project":null,"ended":false,"waiting":null,"commands":[],"recent":[],"subagents":[],"groups":[{"name":"node","count":3,"mb":170,"cpu":149,"oldestS":7200},{"name":"npm","count":3,"mb":470,"cpu":98,"oldestS":240,"headroom":{"jobId":7,"type":"test-suite","label":null,"state":"running"}},{"name":"node","count":1,"mb":40,"cpu":0,"oldestS":60,"headroom":{"jobId":8,"type":"rust-build","label":null,"state":"waiting"}},{"name":"zsh","count":1,"mb":2,"cpu":0,"oldestS":7200}],"loops":{"count":2,"shell":"zsh","oldestS":10800,"mb":4},"spinning":1},{"kind":"codex","pid":3000,"ageS":7200,"mb":80,"cpu":0.7,"idle":false,"totals":{"procs":3,"mb":502,"cpu":230},"session":null,"title":null,"project":null,"ended":false,"waiting":null,"commands":[],"recent":[],"subagents":[],"groups":[{"name":"rustc","count":1,"mb":300,"cpu":150,"oldestS":480},{"name":"cargo","count":1,"mb":200,"cpu":80,"oldestS":540},{"name":"bash","count":1,"mb":2,"cpu":0,"oldestS":600}],"loops":{"count":0,"shell":null,"oldestS":null,"mb":0},"spinning":0},{"kind":"claude","pid":2000,"ageS":3600,"mb":100,"cpu":0.1,"idle":true,"totals":{"procs":0,"mb":0,"cpu":0},"session":null,"title":null,"project":null,"ended":false,"waiting":null,"commands":[],"recent":[],"subagents":[],"groups":[],"loops":{"count":0,"shell":null,"oldestS":null,"mb":0},"spinning":0}]"#
  let AGENTTEXT = #""1 spinning (1.0 cores), 2 waiting loops, oldest 3h00m\nspinning (alive over 10 min, CPU time at least 80% of age: a full core the whole time):\n  node (pid 1500)  33m20s old, 31m40s CPU, 20 MB\nwaiting loops (shells with a sleep child; a pile of these means forgotten wait loops):\n  zsh (pid 1200)  1 sleep, running 3h\n  zsh (pid 1210)  1 sleep, running 2h\nlong-lived node, cargo, rustc, postgres and shells (parent not launchd):\n  zsh (pid 1200)  3h00m old, 1 MB\n  zsh (pid 1100)  2h00m old, 2 MB\n  node (pid 1101)  2h00m old, 100 MB\n  zsh (pid 1210)  1h30m old, 1 MB\n  node (pid 1102)  1h00m old, 50 MB\n  node (pid 1500)  33m20s old, 20 MB\n  bash (pid 3002)  10m00s old, 2 MB\n  cargo (pid 3003)  9m00s old, 200 MB\n  rustc (pid 3004)  8m00s old, 300 MB\n  node (pid 1300)  4m00s old, 40 MB\nagents (Claude Code and Codex sessions, titled when the session has a title; their running commands by the name the agent gave them, subagents and what they run, other processes by name only):\n  claude (pid 1000)  16h old, 250 MB; 11 processes, 646 MB, 247% CPU, 1 spinning\n    zsh+sleep x2 waiting loops, oldest 3h\n    node x3  170 MB, 149% CPU, oldest 2h\n    npm x3  headroom: test-suite (job 7, running)  470 MB, 98% CPU, oldest 4m\n    node  headroom: rust-build (job 8, waiting)  40 MB, 0% CPU, oldest 1m\n    zsh  2 MB, 0% CPU, oldest 2h\n  codex (pid 3000)  2h old, 80 MB; 3 processes, 502 MB, 230% CPU\n    rustc  300 MB, 150% CPU, oldest 8m\n    cargo  200 MB, 80% CPU, oldest 9m\n    bash  2 MB, 0% CPU, oldest 10m\n  claude (pid 2000)  1h old, 100 MB, idle\nHeadroom only reports these; it stops nothing.""#
  let AGENTPROCS = #"[{"pid":1000,"ppid":900,"ageS":57600,"cpuS":300,"pcpu":1,"rssMB":200,"name":"claude"},{"pid":1001,"ppid":1000,"ageS":57540,"cpuS":10,"pcpu":0.5,"rssMB":50,"name":"claude"},{"pid":1100,"ppid":1001,"ageS":7200,"cpuS":1,"pcpu":0,"rssMB":2,"name":"zsh"},{"pid":1101,"ppid":1100,"ageS":7200,"cpuS":30,"pcpu":40,"rssMB":100,"name":"node"},{"pid":1102,"ppid":1100,"ageS":3600,"cpuS":10,"pcpu":10,"rssMB":50,"name":"node"},{"pid":1200,"ppid":1001,"ageS":10800,"cpuS":0.5,"pcpu":0,"rssMB":1,"name":"zsh"},{"pid":1201,"ppid":1200,"ageS":5,"cpuS":0,"pcpu":0,"rssMB":1,"name":"sleep"},{"pid":1210,"ppid":1001,"ageS":5400,"cpuS":0.5,"pcpu":0,"rssMB":1,"name":"zsh"},{"pid":1211,"ppid":1210,"ageS":2,"cpuS":0,"pcpu":0,"rssMB":1,"name":"sleep"},{"pid":1300,"ppid":1001,"ageS":240,"cpuS":1,"pcpu":1,"rssMB":40,"name":"node"},{"pid":1301,"ppid":1300,"ageS":238,"cpuS":2,"pcpu":2,"rssMB":30,"name":"npm"},{"pid":1302,"ppid":1301,"ageS":230,"cpuS":180,"pcpu":95,"rssMB":400,"name":"node"},{"pid":1400,"ppid":1001,"ageS":60,"cpuS":0.2,"pcpu":0,"rssMB":40,"name":"node"},{"pid":1500,"ppid":1001,"ageS":2000,"cpuS":1900,"pcpu":99,"rssMB":20,"name":"node"},{"pid":2000,"ppid":1,"ageS":3600,"cpuS":5,"pcpu":0.1,"rssMB":100,"name":"claude"},{"pid":3000,"ppid":1,"ageS":7200,"cpuS":20,"pcpu":0.5,"rssMB":60,"name":"codex"},{"pid":3001,"ppid":3000,"ageS":7200,"cpuS":5,"pcpu":0.2,"rssMB":20,"name":"codex-code-mode-host"},{"pid":3002,"ppid":3001,"ageS":600,"cpuS":0.1,"pcpu":0,"rssMB":2,"name":"bash"},{"pid":3003,"ppid":3002,"ageS":540,"cpuS":120,"pcpu":80,"rssMB":200,"name":"cargo"},{"pid":3004,"ppid":3003,"ageS":480,"cpuS":60,"pcpu":150,"rssMB":300,"name":"rustc"}]"#
  let SESS = #"[{"kind":"claude","pid":4000,"ageS":18000,"mb":200,"cpu":2,"idle":false,"totals":{"procs":8,"mb":169,"cpu":53},"session":"5e5510aa","title":"Fix checkout flow with a title that is far too long to show…","project":"shop","ended":false,"waiting":{"kind":"permission","ageS":5},"commands":[{"name":"Server","ageS":199,"count":2,"mb":52,"cpu":3,"procs":[{"name":"zsh","count":1},{"name":"node","count":1}],"headroom":null,"agentId":null,"loop":false},{"name":"Run tests","ageS":29,"count":2,"mb":102,"cpu":50,"procs":[{"name":"zsh","count":1},{"name":"node","count":1}],"headroom":null,"agentId":null,"loop":false}],"recent":[{"sid":"5e5510aa-1234-4cde-9abc-1234567890ab","running":[{"id":"toolu_2","sid":"5e5510aa-1234-4cde-9abc-1234567890ab","agentId":null,"count":2,"mb":102,"cpu":50,"headroom":false},{"id":"toolu_3","sid":"5e5510aa-1234-4cde-9abc-1234567890ab","agentId":"aX","count":0,"mb":0,"cpu":0,"headroom":false},{"id":"toolu_6","sid":"5e5510aa-1234-4cde-9abc-1234567890ab","agentId":null,"count":2,"mb":52,"cpu":3,"headroom":false},{"id":"toolu_7","sid":"5e5510aa-1234-4cde-9abc-1234567890ab","agentId":"aY","count":2,"mb":3,"cpu":0,"headroom":false,"name":"sleep"}]}],"subagents":[{"id":"aX","description":"Server: stay up under load","agentType":"general-purpose","model":"opus","effort":"medium","lastActiveS":20,"startedS":1799999600,"commands":[{"name":"Ask first","ageS":60,"count":0,"mb":0,"cpu":0,"procs":[],"headroom":null,"agentId":"aX","loop":false}],"quiet":false,"recent":[{"x":1}]},{"id":"aY","description":"Find the slow query","agentType":"Explore","model":null,"effort":null,"lastActiveS":400,"startedS":1799999650,"commands":[{"name":"sleep","ageS":299,"count":2,"mb":3,"cpu":0,"procs":[{"name":"zsh","count":1},{"name":"sleep","count":1}],"headroom":null,"agentId":"aY","loop":true}],"quiet":false,"recent":[]},{"id":"aQ","description":"Started before the hooks","agentType":"general-purpose","model":null,"effort":null,"lastActiveS":30,"startedS":1799999910,"commands":[],"quiet":false,"recent":[]}],"groups":[{"name":"node","count":1,"mb":10,"cpu":0,"oldestS":98},{"name":"zsh","count":1,"mb":2,"cpu":0,"oldestS":99}],"loops":{"count":1,"shell":"zsh","oldestS":299,"mb":3},"spinning":0},{"kind":"claude","pid":6000,"ageS":3600,"mb":100,"cpu":1,"idle":true,"totals":{"procs":0,"mb":0,"cpu":0},"session":null,"title":null,"project":null,"ended":false,"waiting":null,"commands":[],"recent":[{"sid":null,"running":[]}],"subagents":[],"groups":[],"loops":{"count":0,"shell":null,"oldestS":null,"mb":0},"spinning":0}]"#
  let SESSTEXT = #""0 spinning (0.0 cores), 1 waiting loop, oldest 4m59s\nspinning (alive over 10 min, CPU time at least 80% of age: a full core the whole time):\n  none\nwaiting loops (shells with a sleep child; a pile of these means forgotten wait loops):\n  zsh (pid 4300)  1 sleep, running 5m\nlong-lived node, cargo, rustc, postgres and shells (parent not launchd):\n  zsh (pid 4300)  4m59s old, 2 MB\n  zsh (pid 4200)  3m19s old, 2 MB\n  node (pid 4201)  3m18s old, 50 MB\n  zsh (pid 4500)  1m39s old, 2 MB\n  node (pid 4501)  1m38s old, 10 MB\n  zsh (pid 4100)  29s old, 2 MB\n  node (pid 4101)  28s old, 100 MB\nagents (Claude Code and Codex sessions, titled when the session has a title; their running commands by the name the agent gave them, subagents and what they run, other processes by name only):\n  claude (pid 4000) \"Fix checkout flow with a title that is far too long to show…\" in shop  5h old, 200 MB; 8 processes, 169 MB, 53% CPU\n    waiting for you: a permission prompt, for 5s\n    \"Server\"  not through Headroom  running 3m, 52 MB, 3% CPU (zsh node)\n    \"Run tests\"  not through Headroom  running 29s, 102 MB, 50% CPU (zsh node)\n    subagent \"Server: stay up under load\" (general-purpose, opus medium)  last active 20s ago\n      \"Ask first\"  not through Headroom  running 1m, no process yet (it may wait for a permission prompt)\n    subagent \"Find the slow query\" (Explore)  last active 7m ago\n      \"sleep\"  not through Headroom  running 5m, 3 MB, 0% CPU (zsh sleep), wait loop: only shells and sleep for over 2m\n    subagent \"Started before the hooks\" (general-purpose)  last active 30s ago\n    zsh+sleep x1 waiting loop, oldest 5m\n    node  10 MB, 0% CPU, oldest 2m\n    zsh  2 MB, 0% CPU, oldest 2m\n  claude (pid 6000)  1h old, 100 MB, idle\nHeadroom only reports these; it stops nothing.""#
  let SESSLINES = #"["\"Fix checkout flow with a title that is far too long to show…\" in shop (claude 4000): 4 commands running, 3 subagents, waiting for a permission prompt for 5s, 1 wait loop","claude 6000: idle"]"#

  func text(_ s: String) -> String { try! JSON.parse(s).jsText }

  @Test("agents output equals Node's for the plain fixture") func plain() {
    let rows = Procs.parseProcs(Cases.AGENT_PS)
    let list = Procs.agents(rows, Cases.AGENT_JOBS)
    #expect(JSON(list).stringify() == AGENT)
    #expect(Procs.procsText(leftoversWith(rows, list)) == text(AGENTTEXT))
    #expect(JSON(Procs.agentProcs(rows)).stringify() == AGENTPROCS)
  }

  func leftoversWith(_ rows: [JSON], _ list: [JSON]) -> JSON {
    var d = Procs.leftovers(rows)
    d["agents"] = .array(list)
    return d
  }

  @Test("pairUp: closest in time order, denied lines skipped, same-second commands keep their order") func pairUp() {
    func r(_ t: Double, _ i: Double, _ name: String) -> JSON { ["t": .number(t), "i": .number(i), "name": .string(name)] }
    func get(_ p: [(pid: Double, rec: JSON)], _ pid: Double) -> JSON { p.first { $0.pid == pid }?.rec["name"] ?? nil }
    let p = Procs.pairUp([r(100, 0, "A"), r(100, 1, "B")], [["pid": 11, "start": 100.6], ["pid": 10, "start": 100.3]])
    #expect([get(p, 10), get(p, 11)] == ["A", "B"])
    let q = Procs.pairUp([r(100, 0, "denied"), r(103, 1, "retry")], [["pid": 20, "start": 103.4]])
    #expect(get(q, 20) == "retry")
    #expect(Procs.pairUp([r(100, 0, "late")], [["pid": 30, "start": 111]]).isEmpty)
    #expect(Procs.pairUp([r(100, 0, "early")], [["pid": 31, "start": 97.9]]).isEmpty)
  }

  @Test("agents: names live commands by start time, keeps Headroom jobs once, leaves unnamed processes as groups") func named() {
    let rows = Procs.parseProcs(Cases.NAMED_PS)
    let names = JSON(Now.parseNames(Cases.NAMED_LINES))
    let list = Procs.agents(rows, Cases.NAMED_JOBS, names: names, at: Cases.NAMED_AT)
    #expect(JSON(list).stringify() == NAMED)
    #expect(Procs.procsText(leftoversWith(rows, list)) == text(NAMEDTEXT))
    #expect(JSON(list.map { .string(Procs.sessionLine($0)) }).stringify() == LINES)
    let gone = rows.filter { ![4200, 4201, 4202].contains($0["pid"].jsNum) }
    let after = Procs.agents(gone, Cases.NAMED_JOBS, names: names, at: Cases.NAMED_AT).first { $0["pid"] == 4000 }!
    #expect(after["commands"].array.map { $0["name"] } == ["Watch the build log", "Run the tests through Headroom"])
    #expect(Procs.agents(rows, Cases.NAMED_JOBS).first { $0["pid"] == 4000 }!["commands"] == [])
    let later = Procs.agents(rows, Cases.NAMED_JOBS, names: names, at: Cases.NAMED_AT + 3600000).first { $0["pid"] == 4000 }!
    #expect(later["commands"] == [])
  }

  @Test("agents: a line whose agent process is gone names a process only when exactly one fits") func lone() {
    let T = Cases.NAMED_AT / 1000
    let ps = """
        PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM
       4000     1  4000    05:00:00   1:00.00   2.0 204800 claude
       4100  4000  4100       00:20   0:00.10   0.0   2048 zsh
       4500  4000  4500       00:50   0:00.10   0.0   2048 zsh
       4600  4000  4600       00:51   0:00.10   0.0   2048 zsh

      """
    let one = Procs.agents(Procs.parseProcs(ps), [], names: JSON(Now.parseNames("\((T - 21).js) 9999 Lone one\t:\n")), at: Cases.NAMED_AT)[0]
    #expect(one["commands"].array.map { $0["name"] } == ["Lone one"])
    let two = Procs.agents(Procs.parseProcs(ps), [], names: JSON(Now.parseNames("\((T - 51).js) 9999 Which one\t:\n")), at: Cases.NAMED_AT)[0]
    #expect(two["commands"] == [])
  }

  static let SID = "5e5510aa-1234-4cde-9abc-1234567890ab"
  static let AT: Double = 1800000000000
  static let SPS = """
      PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM
     4000     1  4000    05:00:00   1:00.00   2.0 204800 claude
     4100  4000  4100       00:29   0:00.10   0.0   2048 /bin/zsh
     4101  4100  4100       00:28   0:05.00  50.0 102400 node
     4200  4000  4200       03:19   0:00.10   0.0   2048 /bin/zsh
     4201  4200  4200       03:18   0:01.00   3.0  51200 node
     4300  4000  4300       04:59   0:00.10   0.0   2048 /bin/zsh
     4301  4300  4300       00:03   0:00.00   0.0    512 sleep
     4500  4000  4500       01:39   0:00.10   0.0   2048 /bin/zsh
     4501  4500  4500       01:38   0:00.10   0.0  10240 node
     6000     1  6000    01:00:00   0:10.00   1.0 102400 claude

    """

  func setTime(_ f: String, _ t: Double) {
    try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: t)], ofItemAtPath: f)
  }

  @Test("sessions: titles, waiting, subagents, stale and ended commands, recent, equal to Node") func sessions() throws {
    let T = Self.AT / 1000, SID = Self.SID
    let dir = joinPath(NSTemporaryDirectory(), "headroom-procs-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = joinPath(dir, "state"), root = joinPath(dir, "projects")
    let folder = joinPath(root, "-Users-me-Code-shop", SID)
    try mkdirp(joinPath(folder, "subagents"))
    try writeText(joinPath(folder, "custom-title.json"), #"{"customTitle":"Fix checkout flow with a title that is far too long to show in a thin side column","by":"host"}"#)
    func sub(_ id: String, _ meta: String, _ ageS: Double) throws {
      let f = joinPath(folder, "subagents", "agent-\(id).jsonl")
      try writeText(f, "{\"never\":\"parsed\"}\n")
      let m = joinPath(folder, "subagents", "agent-\(id).meta.json")
      try writeText(m, meta)
      let t = (Self.AT - ageS * 1000) / 1000
      setTime(f, t)
      setTime(m, t - 60)
    }
    try sub("aX", #"{"agentType":"general-purpose","description":"Server: stay up under load","model":"opus","effort":"medium","toolUseId":"toolu_x"}"#, 20)
    try sub("aY", #"{"agentType":"Explore","description":"Find the slow query"}"#, 400)
    try sub("aQ", #"{"agentType":"general-purpose","description":"Started before the hooks"}"#, 30)
    try sub("aS", #"{"description":"Stopped one"}"#, 10)
    try sub("aOld", #"{"description":"Long done"}"#, 1200)
    for d in ["now", "events", "sessions"] { try mkdirp(joinPath(state, d)) }
    func rec(_ dt: Double, _ name: String, _ u: String, _ agent: String = "-", _ bg: Int = 0) -> String { "\((T - dt).js) 4000 \(name)\t: =\(u) \(agent) \(bg)" }
    let now = [rec(100, "Build it", "toolu_1"), rec(30, "Run tests", "toolu_2"), rec(60, "Ask first", "toolu_3", "aX"), rec(50, "Denied one", "toolu_4"), rec(40, "Quick one", "toolu_5"),
               rec(200, "Server", "toolu_6", "-", 1), rec(300, "", "toolu_7", "aY"), "\((T - 100).js) 4000 Old style line\t:"].joined(separator: "\n") + "\n"
    let events = ["\((T - 400).js) 4000 SubagentStart\t: a=aX t=general-purpose", "\((T - 350).js) 4000 SubagentStart\t: a=aY t=Explore", "\((T - 340).js) 4000 SubagentStart\t: a=aS t=Explore",
                  "\((T - 330).js) 4000 SubagentStop\t: a=aS t=Explore", "\((T - 199).js) 4000 PostToolUse\t: u=toolu_6 d=40", "\((T - 90).js) 4000 PostToolUse\t: u=toolu_1 d=10000",
                  "\((T - 39).js) 4000 PostToolUse\t: u=toolu_5 d=300", "\((T - 5).js) 4000 Notification\t: n=permission_prompt"].joined(separator: "\n") + "\n"
    try writeText(joinPath(state, "now", SID), now)
    try writeText(joinPath(state, "events", SID), events)
    try writeText(joinPath(state, "sessions", SID), "4000\t\(folder).jsonl\t/Users/me/Code/shop\n")
    let facts = Sessions.sessionFacts(state, live: { $0 == 4000 }, root: root, now: Self.AT)
    let rows = Procs.parseProcs(Self.SPS)
    let list = Procs.agents(rows, [], at: Self.AT, sessions: facts, recent: { f, running in
      ["main": [["sid": f["sid"].or(.null), "running": running]], "subs": ["aX": [["x": 1]]]]
    })
    #expect(JSON(list).stringify().replacingOccurrences(of: dir, with: "DIR") == SESS)
    #expect(Procs.procsText(leftoversWith(rows, list)) == text(SESSTEXT))
    #expect(JSON(list.map { .string(Procs.sessionLine($0)) }).stringify() == SESSLINES)
  }
}
