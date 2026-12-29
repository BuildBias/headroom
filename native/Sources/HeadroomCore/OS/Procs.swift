import Foundation

public enum Procs {
  public static let PROCS_ARGS = ["-Ao", "pid,ppid,pgid,etime,time,pcpu,rss,comm"]
  static let LONG: Set<String> = ["node", "cargo", "rustc", "postgres", "sh", "zsh", "bash", "-zsh", "-bash", "-sh"]
  static let SHELLS: Set<String> = ["sh", "zsh", "bash", "dash", "fish", "-zsh", "-bash", "-sh"]
  public static let AGENTS: [String: String] = ["claude": "claude", "codex": "codex", "codex-code-mode-host": "codex"]

  static let cutRe = rx("^(npm|npx|pnpm|yarn|node|bun|deno|python3?|ruby|sh|bash|zsh)\\s.*$")

  public static func cut(_ n: JSON) -> String {
    cutRe.replace(basename(n.isNull ? "?" : n.jsText), "$1").jsSlice(0, 60)
  }

  static func spins(_ r: JSON, _ after: Double = 600, _ share: Double = 0.8) -> Bool {
    guard let age = r["ageS"].asDouble, let cpu = r["cpuS"].asDouble else { return false }
    return spins(age, cpu, after, share)
  }

  static func spins(_ ageS: Double, _ cpuS: Double, _ after: Double = 600, _ share: Double = 0.8) -> Bool { ageS > after && cpuS >= share * ageS }

  static let clockRe = rx("^(?:\\d+-)?[\\d:.]*\\d$")

  public static func parseClock(_ t: String?) -> JSON {
    guard let t, !t.isEmpty, clockRe.test(t) else { return .null }
    var d = 0.0, rest = t
    if t.contains("-") {
      let parts = t.components(separatedBy: "-")
      d = Double(parts[0]) ?? .nan
      rest = parts.count > 1 ? parts[1] : ""
    }
    let total = rest.components(separatedBy: ":").reversed().enumerated().reduce(0.0) { s, iv in s + (JSON.string(iv.element).jsNum) * pow(60, Double(iv.offset)) }
    return .number(d * 86400 + total)
  }

  static let rowRe = rx("^\\s*(\\d+)\\s+(\\d+)\\s+(\\d+)\\s+(\\S+)\\s+(\\S+)\\s+([\\d.,]+)\\s+(\\d+)\\s+(.+?)\\s*$")

  public static func parseProcs(_ text: String?) -> [JSON] {
    (text ?? "").components(separatedBy: "\n").dropFirst().compactMap { l -> JSON? in
      guard let m = rowRe.exec(l) else { return nil }
      return [
        "pid": .number(Double(m[1]!)!), "ppid": .number(Double(m[2]!)!), "pgid": .number(Double(m[3]!)!), "ageS": parseClock(m[4]), "cpuS": parseClock(m[5]),
        "pcpu": .number(JSON.string(m[6]!.replacingOccurrences(of: ",", with: ".", options: [], range: m[6]!.range(of: ","))).jsNum),
        "rssMB": .number(jsRound(Double(m[7]!)! / 1024)), "name": .string(basename(m[8]!)),
      ]
    }
  }

  public static func leftovers(_ rows: [JSON], spinAfterS: Double = 600, spinShare: Double = 0.8, top: Int = 10) -> JSON {
    var byPid: [Double: JSON] = [:]
    for r in rows { byPid[r["pid"].jsNum] = r }
    let spinning = jsSort(rows.filter { spins($0, spinAfterS, spinShare) }) { $1["cpuS"].jsNum - $0["cpuS"].jsNum }
      .map { r -> JSON in ["pid": r["pid"], "name": r["name"], "ageS": r["ageS"], "cpuS": r["cpuS"], "mb": r["rssMB"]] }
    var order: [Double] = [], shells: [Double: JSON] = [:]
    for r in rows where r["name"].asString == "sleep" {
      let ppid = r["ppid"].jsNum
      var g = shells[ppid] ?? {
        let p = byPid[ppid]
        return ["pid": r["ppid"], "name": p.map { $0["name"] } ?? "unknown", "ageS": (p.map { $0["ageS"] } ?? .null).or(r["ageS"]), "sleeps": 0]
      }()
      if shells[ppid] == nil { order.append(ppid) }
      g["sleeps"] = .number(g["sleeps"].jsNum + 1)
      shells[ppid] = g
    }
    let loops = jsSort(order.map { shells[$0]! }) { $1["ageS"].jsNum - $0["ageS"].jsNum }
    let longLived = Array(jsSort(rows.filter { LONG.contains($0["name"].asString ?? "") && $0["ppid"].asDouble != 1 }) { $1["ageS"].jsNum - $0["ageS"].jsNum }.prefix(top))
      .map { r -> JSON in
        let name = r["name"].jsText
        return ["pid": r["pid"], "name": .string(name.hasPrefix("-") ? String(name.dropFirst()) : name), "ageS": r["ageS"], "mb": r["rssMB"]]
      }
    let cores = jsRound(spinning.reduce(0.0) { $0 + $1["cpuS"].jsNum / $1["ageS"].jsNum } * 10) / 10
    let ages = (spinning + loops).map { $0["ageS"].jsNum }
    let oldestS: JSON = ages.isEmpty ? .null : .number(ages.max()!)
    let summary = "\(spinning.count) spinning (\(toFixed(cores, 1)) cores), \(loops.count) waiting loop\(loops.count == 1 ? "" : "s")\(oldestS.isNull ? "" : ", oldest \(Format.span(oldestS))")"
    return [
      "summary": .string(summary), "spinningCount": JSON(spinning.count), "cores": .number(cores), "loopCount": JSON(loops.count), "oldestS": oldestS,
      "spinning": .array(spinning), "loops": .array(loops), "longLived": .array(longLived),
    ]
  }

  static func round1(_ v: Double) -> Double { jsRound(v * 10) / 10 }

  static func childrenOf(_ rows: [JSON]) -> [Double: [JSON]] {
    var kids: [Double: [JSON]] = [:]
    for r in rows where r["ppid"] != r["pid"] { kids[r["ppid"].jsNum, default: []].append(r) }
    return kids
  }

  public static func dated(_ row: JSON, _ sampledS: Double, argv: (Double) -> [String]? = Shell.argv) -> JSON {
    var r = row
    if let age = row["ageS"].asDouble { r["start"] = .number(jsRound(sampledS - age)) }
    guard let list = argv(row["pid"].jsNum) else { return r }
    let (command, wrapped) = Shell.command(list)
    r["print"] = command.map { .string(Shell.print($0)) } ?? .null
    r["wrapped"] = .bool(wrapped)
    if let command, Types.locate(command) != nil { r["ends"] = true }
    return r
  }

  public static func agentProcs(_ rows: [JSON]) -> [JSON] {
    let kids = childrenOf(rows)
    var keep: [Double: JSON] = [:]
    var todo = rows.filter { AGENTS[cut($0["name"])] != nil }
    while let r = todo.popLast() {
      let pid = r["pid"].jsNum
      if keep[pid] != nil { continue }
      keep[pid] = r
      todo.append(contentsOf: kids[pid] ?? [])
    }
    return keep.keys.sorted().map { pid -> JSON in
      let r = keep[pid]!
      return ["pid": r["pid"], "ppid": r["ppid"], "ageS": r["ageS"], "cpuS": r["cpuS"], "pcpu": r["pcpu"], "rssMB": r["rssMB"], "name": .string(cut(r["name"]))]
    }
  }

  static func sum(_ list: [JSON], _ k: String) -> Double { list.reduce(0.0) { $0 + $1[k].jsNum } }

  static func group(_ list: [JSON], _ name: String, _ extra: [(String, JSON)] = []) -> JSON {
    var g: JSON = [
      "name": .string(name), "count": JSON(list.count), "mb": .number(sum(list, "rssMB")), "cpu": .number(round1(sum(list, "pcpu"))),
      "oldestS": list.isEmpty ? .null : .number(list.map { $0["ageS"].jsNum }.max()!),
    ]
    for (k, v) in extra { g[k] = v }
    return g
  }

  public static let NAME_WINDOW: (Double, Double) = (-2, 10)

  struct Top: Equatable {
    let pid: Double
    let start: Double
    let id: Int
  }

  struct Cell {
    let n: Double
    let cost: Double
    let id: Int
  }

  static func pairIdx(_ recs: [JSON], _ tops: [Top], _ window: (Double, Double) = NAME_WINDOW) -> [(pid: Double, rec: Int)] {
    if recs.isEmpty || tops.isEmpty { return [] }
    let R = jsSort(Array(recs.indices)) { a, b in
      let d = recs[a]["t"].jsNum - recs[b]["t"].jsNum
      return d != 0 && !d.isNaN ? d : recs[a]["i"].jsNum - recs[b]["i"].jsNum
    }
    let T = jsSort(tops) { a, b in a.start - b.start != 0 ? a.start - b.start : a.pid - b.pid }
    let zero = Cell(n: 0, cost: 0, id: 0)
    var next = 1
    var f = Array(repeating: [Cell](), count: R.count)
    func at(_ i: Int, _ j: Int) -> Cell { i < 0 || j < 0 ? zero : f[i][j] }
    func better(_ a: Cell, _ b: Cell) -> Bool { a.n > b.n || (a.n == b.n && a.cost < b.cost) }
    for (i, ri) in R.enumerated() {
      for (j, top) in T.enumerated() {
        let up = at(i - 1, j), left = at(i, j - 1)
        var b = better(up, left) ? up : left
        let d = top.start - recs[ri]["t"].jsNum
        if d >= window.0 && d <= window.1 {
          let p = at(i - 1, j - 1)
          let c = Cell(n: p.n + 1, cost: p.cost + abs(d - 0.5), id: next)
          next += 1
          if better(c, b) { b = c }
        }
        f[i].append(b)
      }
    }
    var pairs: [(pid: Double, rec: Int)] = []
    var i = R.count - 1, j = T.count - 1
    while i >= 0 && j >= 0 {
      if f[i][j].id == at(i - 1, j).id { i -= 1 }
      else if f[i][j].id == at(i, j - 1).id { j -= 1 }
      else {
        pairs.append((T[j].pid, R[i]))
        i -= 1
        j -= 1
      }
    }
    return pairs
  }

  public static func pairUp(_ recs: [JSON], _ tops: [JSON], _ window: (Double, Double) = NAME_WINDOW) -> [(pid: Double, rec: JSON)] {
    let t = tops.enumerated().map { Top(pid: $1["pid"].jsNum, start: $1["start"].jsNum, id: $0) }
    return pairIdx(recs, t, window).map { ($0.pid, recs[$0.rec]) }
  }

  struct Tree {
    let root: JSON
    let k: String
    var chain: [JSON] = []
    var desc: [(r: JSON, job: JSON)] = []
    var chainPids: Set<Double> = []
  }

  static func nameTops(_ trees: [Tree], _ byPid: [Double: JSON], _ names: [JSON], _ atS: Double?) -> (named: [Double: Int], mine: [[Int]], free: [[Top]]) {
    var named: [Double: Int] = [:]
    var mine = Array(repeating: [Int](), count: trees.count), free = Array(repeating: [Top](), count: trees.count)
    guard let atS, !names.isEmpty else { return (named, mine, free) }
    func startOf(_ r: JSON) -> Double? { r["start"].asDouble ?? r["ageS"].asDouble.map { atS - $0 } }
    func inWindow(_ top: Top, _ n: JSON) -> Bool { top.start - n["t"].jsNum >= NAME_WINDOW.0 && top.start - n["t"].jsNum <= NAME_WINDOW.1 }
    var owner: [Double: Int] = [:]
    for (ti, t) in trees.enumerated() { for r in t.chain { owner[r["pid"].jsNum] = ti } }
    var loose: [Int] = []
    for (ni, n) in names.enumerated() {
      guard let p = n["ppid"].asDouble.flatMap({ byPid[$0] }) else {
        if !n.has("u") { loose.append(ni) }
        continue
      }
      if let s = startOf(p), s > n["t"].jsNum + 2 { continue }
      var t: Int? = nil
      var q: JSON? = p, hop = 0
      while let cur = q, t == nil, hop < 64 {
        t = owner[cur["pid"].jsNum]
        q = cur["ppid"].asDouble.flatMap { byPid[$0] }
        hop += 1
      }
      if let t { mine[t].append(ni) }
    }
    var all: [Top] = []
    var nextId = 0
    for (ti, t) in trees.enumerated() {
      var tops: [Top] = []
      for d in t.desc where t.chainPids.contains(d.r["ppid"].jsNum) {
        guard let s = startOf(d.r) else { continue }
        tops.append(Top(pid: d.r["pid"].jsNum, start: s, id: nextId))
        nextId += 1
      }
      var paired = Set<Double>(), used = Set<Int>()
      func pair(_ recs: [Int], _ list: [Top], _ window: (Double, Double)) {
        for (pid, ri) in pairIdx(recs.map { names[$0] }, list, window) {
          named[pid] = recs[ri]
          paired.insert(pid)
          used.insert(recs[ri])
        }
      }
      var byPrint: [String: [Top]] = [:]
      for x in tops { if let p = byPid[x.pid]?["print"].asString { byPrint[p, default: []].append(x) } }
      for (p, list) in byPrint { pair(mine[ti].filter { names[$0]["print"].asString == p }, list, (NAME_WINDOW.0, .infinity)) }
      let rest = mine[ti].filter { !used.contains($0) }, open = tops.filter { !paired.contains($0.pid) }
      let foreign = open.filter { x in
        let r = byPid[x.pid] ?? .null
        return t.k == "claude" && r.has("wrapped") && !r["wrapped"].truthy
      }
      pair(rest, open.filter { x in !foreign.contains { $0.pid == x.pid } }, NAME_WINDOW)
      let left = tops.filter { !paired.contains($0.pid) }
      free[ti] = left
      all.append(contentsOf: left)
    }
    let fits = loose.map { ni in all.filter { inWindow($0, names[ni]) } }
    for (i, ni) in loose.enumerated() {
      guard fits[i].count == 1 else { continue }
      let x = fits[i][0]
      if named[x.pid] == nil && fits.enumerated().allSatisfy({ k, o in k == i || !o.contains(x) }) { named[x.pid] = ni }
    }
    return (named, mine, free)
  }

  static func counted(_ list: [JSON]) -> JSON {
    var order: [String] = [], by: [String: Int] = [:]
    for r in list {
      let n = dash(cut(r["name"]))
      if by[n] == nil { order.append(n) }
      by[n, default: 0] += 1
    }
    return .array(order.map { ["name": .string($0), "count": JSON(by[$0]!)] })
  }

  static func dash(_ s: String) -> String { s.hasPrefix("-") ? String(s.dropFirst()) : s }

  static let LOOP_S: Double = 120

  static func isLoop(_ rs: [JSON], _ ageS: Double) -> Bool {
    ageS > LOOP_S && rs.contains { cut($0["name"]) == "sleep" } && rs.allSatisfy { cut($0["name"]) == "sleep" || SHELLS.contains(cut($0["name"])) }
  }

  static func ranFor(_ job: JSON?, _ atS: Double?, _ ageS: JSON) -> JSON {
    guard let atS, let start = job?["startedAt"].asDouble else { return ageS }
    return .number(max(0, jsRound(atS - start / 1000)))
  }

  static func headroomOf(_ job: JSON?) -> JSON {
    guard let job, job.truthy else { return .null }
    return ["jobId": job["id"], "type": job["type"], "label": job["label"].or(.null), "state": job["state"]]
  }

  public static func pickSession(_ list: [JSON], _ chainPids: Set<Double>) -> JSON {
    var best: JSON = .null
    for f in list {
      if !f["ppids"].array.contains(where: { $0.asDouble.map(chainPids.contains) ?? false }) { continue }
      if best.isNull || f["lastT"].jsNum > best["lastT"].jsNum { best = f }
    }
    return best
  }

  static func endsHas(_ f: JSON, _ u: JSON) -> Bool {
    let e = f["ends"]
    if e.isArray { return e.array.contains(u) }
    return u.isString && e.has(u.jsText)
  }

  static func subFactsOf(_ f: JSON, _ id: JSON) -> JSON {
    if f.truthy { return Sessions.subFacts(f, id.jsText) }
    return ["id": id, "description": nil, "agentType": nil, "model": nil, "effort": nil, "lastActiveS": nil, "startedS": nil]
  }

  final class Cmd {
    let n: Int
    let top: JSON?
    var list: [(r: JSON, job: JSON)] = []
    var ageS: JSON = .null
    var loop = false
    init(_ n: Int, _ top: JSON?) { self.n = n; self.top = top }
  }

  static func serverOf(_ c: Cmd) -> JSON {
    guard let top = c.top, top["calm"].truthy, !top["ends"].truthy, let first = c.list.first(where: { $0.r["ports"].truthy })?.r else { return .null }
    return ["pid": top["pid"], "ports": JSON(Set(c.list.flatMap { $0.r["ports"].array.compactMap(\.asInt) }).sorted()), "program": first["name"]]
  }

  static func programOf(_ c: Cmd) -> String? {
    if let job = c.list.first(where: { $0.job.truthy })?.job {
      if job["label"].truthy { return job["label"].jsText }
      if let shape = job["shape"].asString { return shape }
    }
    return c.list.map { dash(cut($0.r["name"])) }.first { !$0.isEmpty && !SHELLS.contains($0) }
  }

  public static func agents(_ rows: [JSON], _ jobs: [JSON] = [], names: JSON = nil, at: Double? = nil, sessions: [JSON] = [], recent: ((JSON, JSON) -> JSON)? = nil, idleLimit: ((String, JSON) -> Double)? = nil) -> [JSON] {
    var byPid: [Double: JSON] = [:]
    for r in rows { byPid[r["pid"].jsNum] = r }
    func row(_ pid: JSON) -> JSON? { pid.asDouble.flatMap { byPid[$0] } }
    let kids = childrenOf(rows)
    func kind(_ r: JSON?) -> String? { r.flatMap { AGENTS[cut($0["name"])] } }
    let atS = at.map { $0 / 1000 }
    var facts: [String: JSON] = [:]
    for s in sessions { facts[s["sid"].jsText] = s }
    func factOf(_ n: JSON) -> JSON? { n["sid"].asString.flatMap { facts[$0] } }
    let records = names.isNull ? sessions.flatMap { $0["records"].array } : names.array
    var jobAt: [Double: JSON] = [:]
    for j in jobs { for p in [j["pid"], j["childPid"]] where p.truthy { jobAt[p.jsNum] = j } }
    let roots = rows.filter { kind($0) != nil && kind(row($0["ppid"])) != kind($0) }
    let trees = roots.map { root -> Tree in
      let k = kind(root)!
      var t = Tree(root: root, k: k)
      var seen = Set<Double>()
      var todo: [(JSON, Bool, JSON)] = [(root, true, .null)]
      while let (r, inChain, job) = todo.popLast() {
        let pid = r["pid"].jsNum
        if seen.contains(pid) { continue }
        seen.insert(pid)
        if inChain { t.chain.append(r) } else { t.desc.append((r, job)) }
        for c in kids[pid] ?? [] {
          let same = inChain && kind(c) == k
          todo.append((c, same, same ? .null : jobAt[c["pid"].jsNum] ?? job))
        }
      }
      t.chainPids = Set(t.chain.map { $0["pid"].jsNum })
      return t
    }
    let (named, mine, free) = nameTops(trees, byPid, records, atS)
    var out: [JSON] = []
    for (ti, tree) in trees.enumerated() {
      let root = tree.root, k = tree.k, chain = tree.chain, desc = tree.desc, chainPids = tree.chainPids
      var descAt: [Double: (r: JSON, job: JSON)] = [:]
      for d in desc { descAt[d.r["pid"].jsNum] = d }
      var topOrder: [Int] = [], topOf: [Int: JSON] = [:]
      func setTop(_ n: Int, _ r: JSON) {
        if topOf[n] == nil { topOrder.append(n) }
        topOf[n] = r
      }
      for d in desc {
        if let n = named[d.r["pid"].jsNum], chainPids.contains(d.r["ppid"].jsNum) { setTop(n, d.r) }
      }
      let recs = mine[ti]
      func modeOf(_ n: JSON) -> String {
        if !n.has("u") { return "legacy" }
        let f = factOf(n)
        if n["bg"].truthy || !n["u"].truthy || f == nil || f!["firstEventT"].isNull || f!["firstEventT"].jsNum > n["t"].jsNum { return "live" }
        return "fg"
      }
      let open = recs.filter { modeOf(records[$0]) == "fg" && !endsHas(factOf(records[$0])!, records[$0]["u"]) }
      let waitingFg = open.filter { topOf[$0] == nil }
      if waitingFg.count == 1 {
        let n = records[waitingFg[0]]
        let fit = free[ti].filter { $0.start >= n["t"].jsNum - 2 && named[$0.pid] == nil }
        if fit.count == 1, let r = byPid[fit[0].pid] { setTop(waitingFg[0], r) }
      }
      var shown: [(Int, JSON?)] = []
      for ni in recs {
        let n = records[ni]
        let mode = modeOf(n)
        let top = topOf[ni]
        if mode == "legacy" && (!n["name"].truthy || top == nil) { continue }
        if mode == "live" && top == nil { continue }
        if mode == "fg" {
          let f = factOf(n)!
          if endsHas(f, n["u"]) { continue }
          if top == nil && Sessions.stale(n, f, recs.map { records[$0] }.filter { $0["sid"] == n["sid"] }, atS ?? .nan) { continue }
        }
        shown.append((ni, top))
      }
      for ni in topOrder where !records[ni].has("u") && records[ni]["name"].truthy && !recs.contains(ni) { shown.append((ni, topOf[ni])) }
      var cmdOf: [Double: Cmd] = [:]
      var cmds: [Cmd] = []
      for (ni, top) in shown {
        let c = Cmd(ni, top)
        cmds.append(c)
        var todo: [Double] = top.map { [$0["pid"].jsNum] } ?? []
        while let p = todo.popLast() {
          guard cmdOf[p] == nil, let d = descAt[p] else { continue }
          cmdOf[p] = c
          c.list.append(d)
          todo.append(contentsOf: (kids[p] ?? []).map { $0["pid"].jsNum })
        }
        let rs = c.list.map(\.r)
        c.ageS = top.map { $0["ageS"] } ?? (atS.map { .number(max(0, jsRound($0 - records[ni]["t"].jsNum))) } ?? .null)
        c.loop = top != nil && isLoop(rs, c.ageS.jsNum)
      }
      let inDesc = Set(desc.map { $0.r["pid"].jsNum })
      func isLoopSleep(_ d: (r: JSON, job: JSON)) -> Bool {
        let owner = cmdOf[d.r["pid"].jsNum]
        return !d.job.truthy && (owner == nil || owner!.loop) && cut(d.r["name"]) == "sleep" && inDesc.contains(d.r["ppid"].jsNum)
          && SHELLS.contains(cut(row(d.r["ppid"])?["name"] ?? .null))
      }
      let sleeps = desc.filter(isLoopSleep)
      var shellOrder: [Double] = []
      for d in sleeps where !shellOrder.contains(d.r["ppid"].jsNum) { shellOrder.append(d.r["ppid"].jsNum) }
      let shells = Set(shellOrder)
      let loopShells = shellOrder.compactMap { byPid[$0] }
      let loops: JSON = [
        "count": JSON(sleeps.count), "shell": loopShells.isEmpty ? .null : .string(dash(cut(loopShells[0]["name"]))),
        "oldestS": loopShells.isEmpty ? .null : .number(loopShells.map { $0["ageS"].jsNum }.max()!),
        "mb": .number(sum(sleeps.map(\.r) + loopShells, "rssMB")),
      ]
      var plainOrder: [String] = [], plain: [String: [JSON]] = [:]
      var gatedOrder: [String] = [], gated: [String: (job: JSON, list: [JSON])] = [:]
      for d in desc {
        if cmdOf[d.r["pid"].jsNum] != nil { continue }
        if d.job.truthy {
          let id = d.job["id"].jsText
          if gated[id] == nil { gatedOrder.append(id); gated[id] = (d.job, []) }
          gated[id]!.list.append(d.r)
        } else if !isLoopSleep(d) && !shells.contains(d.r["pid"].jsNum) {
          let n = dash(cut(d.r["name"]))
          if plain[n] == nil { plainOrder.append(n) }
          plain[n, default: []].append(d.r)
        }
      }
      let groups = jsSort(plainOrder.map { group(plain[$0]!, $0) } + gatedOrder.map { id -> JSON in
        let g = gated[id]!
        let who = row(g.job["childPid"]) ?? row(g.job["pid"]) ?? g.list[0]
        var out = group(g.list, cut(who["name"]), [("headroom", headroomOf(g.job))])
        out["oldestS"] = ranFor(g.job, atS, out["oldestS"])
        return out
      }) { a, b in
        let c = b["cpu"].jsNum - a["cpu"].jsNum
        return c != 0 ? c : b["mb"].jsNum - a["mb"].jsNum
      }
      let commands = jsSort(cmds.map { c -> JSON in
        let n = records[c.n]
        let rs = c.list.map(\.r)
        let job = c.list.first { $0.job.truthy }?.job
        var x: JSON = [
          "name": n["name"].or(JSON(programOf(c) ?? "command")), "ageS": ranFor(job, atS, c.ageS), "count": JSON(rs.count), "mb": .number(sum(rs, "rssMB")), "cpu": .number(round1(sum(rs, "pcpu"))),
          "procs": counted(rs), "headroom": headroomOf(job), "agentId": n["agentId"].or(.null), "loop": .bool(c.loop),
        ]
        let server = job.map { $0["ports"].truthy ? ["ports": $0["ports"]] : .null } ?? serverOf(c)
        if server.truthy { x["server"] = server }
        return x
      }) { $1["ageS"].jsNum - $0["ageS"].jsNum }
      let work = desc.filter { $0.job["state"].asString != "waiting" }.map(\.r)
      let f = pickSession(sessions, chainPids)
      var subagents = f["subagents"].array.map { s -> JSON in var x = s; x["commands"] = []; return x }
      var subAt: [String: Int] = [:]
      for (i, s) in subagents.enumerated() { subAt[s["id"].jsText] = i }
      var main: [JSON] = []
      for c in commands {
        if !c["agentId"].truthy { main.append(c); continue }
        let id = c["agentId"].jsText
        if subAt[id] == nil {
          var s = subFactsOf(f, c["agentId"])
          s["commands"] = []
          subAt[id] = subagents.count
          subagents.append(s)
        }
        subagents[subAt[id]!]["commands"].append(c)
      }
      for i in subagents.indices {
        let s = subagents[i]
        subagents[i]["quiet"] = .bool(s["commands"].array.isEmpty && !s["lastActiveS"].isNull && s["lastActiveS"].jsNum >= Sessions.QUIET_S)
      }
      var done: JSON = .null
      if let recent {
        let running = JSON(cmds.map { c -> JSON in
          let n = records[c.n]
          let rs = c.list.map(\.r)
          var x: JSON = [
            "id": n["u"].or(.null), "sid": n["sid"].or(.null), "agentId": n["agentId"].or(.null), "count": JSON(c.list.count),
            "mb": .number(sum(rs, "rssMB")), "cpu": .number(sum(rs, "pcpu")), "headroom": .bool(c.list.contains { $0.job.truthy }),
          ]
          if !n["name"].truthy, let p = programOf(c) { x["name"] = .string(p) }
          return x
        })
        done = recent(f, running)
      }
      for i in subagents.indices { subagents[i]["recent"] = done["subs"][subagents[i]["id"].jsText].or([]) }
      var idleLeft: [JSON]? = nil
      if let idleLimit {
        idleLeft = idleOf(desc, { d in !d.job.truthy && cmdOf[d.r["pid"].jsNum] == nil && !isLoopSleep(d) && !shells.contains(d.r["pid"].jsNum) && !Idle.isDaemon(d.r["pid"].jsNum) },
                          byPid: byPid, kids: kids, chainPids: chainPids, limit: { r in idleLimit(dash(cut(r["name"])), f["project"]) }, sid: f["sid"])
      }
      var a: JSON = [
        "kind": .string(k), "pid": root["pid"], "ageS": root["ageS"], "mb": .number(sum(chain, "rssMB")), "cpu": .number(round1(sum(chain, "pcpu"))),
        "idle": .bool(desc.isEmpty && commands.isEmpty && subagents.isEmpty && !f["waiting"].truthy),
        "totals": ["procs": JSON(work.count), "mb": .number(sum(work, "rssMB")), "cpu": .number(round1(sum(work, "pcpu")))],
        "session": f.truthy ? .string(f["sid"].jsText.jsSlice(0, 8)) : .null, "title": f["title"].or(.null), "project": f["project"].or(.null),
        "ended": f["ended"].or(false), "waiting": f["waiting"].or(.null),
        "commands": .array(main), "recent": done["main"].or([]), "subagents": .array(subagents), "groups": .array(groups), "loops": loops,
        "spinning": JSON(desc.filter { spins($0.r) }.count),
      ]
      if let idleLeft { a["idleLeft"] = .array(idleLeft) }
      out.append(a)
    }
    return jsSort(out) { a, b in
      let i = a["idle"].jsNum - b["idle"].jsNum
      if i != 0 { return i }
      let c = b["totals"]["cpu"].jsNum - a["totals"]["cpu"].jsNum
      if c != 0 { return c }
      let m = b["totals"]["mb"].jsNum - a["totals"]["mb"].jsNum
      return m != 0 ? m : a["pid"].jsNum - b["pid"].jsNum
    }
  }

  static func idleOf(_ desc: [(r: JSON, job: JSON)], _ free: ((r: JSON, job: JSON)) -> Bool, byPid: [Double: JSON], kids: [Double: [JSON]], chainPids: Set<Double>,
                     limit: (JSON) -> Double, sid: JSON) -> [JSON] {
    func isShell(_ r: JSON) -> Bool { SHELLS.contains(cut(r["name"])) }
    var inDesc: [Double: (r: JSON, job: JSON)] = [:]
    for d in desc { inDesc[d.r["pid"].jsNum] = d }
    var quiet: [Double: Bool] = [:], size: [Double: Double] = [:]
    func still(_ r: JSON) -> Bool {
      let pid = r["pid"].jsNum
      if quiet[pid] == nil {
        quiet[pid] = false
        let ks = kids[pid] ?? []
        let below = ks.map(still).allSatisfy { $0 }
        quiet[pid] = below && r["idleS"].isNumber && !r["listen"].truthy && r["idleS"].jsNum >= limit(r)
        size[pid] = 1 + ks.reduce(0.0) { $0 + (size[$1["pid"].jsNum] ?? 1) }
      }
      return quiet[pid]!
    }
    func rootOf(_ r: JSON) -> JSON? {
      var p: JSON? = r
      var hop = 0
      while let cur = p, !chainPids.contains(cur["ppid"].jsNum), hop < 64 {
        p = byPid[cur["ppid"].jsNum]
        hop += 1
      }
      if let cur = p, chainPids.contains(cur["ppid"].jsNum) { return cur }
      return nil
    }
    func ups(_ r: JSON) -> [JSON] {
      var out: [JSON] = []
      var p = byPid[r["ppid"].jsNum]
      while let cur = p, inDesc[cur["pid"].jsNum] != nil, out.count < 64 {
        out.append(cur)
        p = byPid[cur["ppid"].jsNum]
      }
      return out
    }
    var out: [JSON] = []
    for d in desc {
      let r = d.r
      if !free(d) || isShell(r) { continue }
      guard let root = rootOf(r), isShell(root), still(root) else { continue }
      let above = ups(r)
      if above.contains(where: { !free(inDesc[$0["pid"].jsNum]!) }) { continue }
      if above.contains(where: { !isShell($0) }) { continue }
      out.append([
        "pid": r["pid"], "name": .string(dash(cut(r["name"]))), "idleS": r["idleS"], "limitS": .number(jsRound(limit(r))), "ageS": r["ageS"],
        "start": r["start"].or(.null), "mb": r["rssMB"].or(0), "count": .number(size[r["pid"].jsNum] ?? 1), "sid": sid,
      ])
    }
    return jsSort(out) { a, b in
      let i = b["idleS"].jsNum - a["idleS"].jsNum
      return i != 0 ? i : a["pid"].jsNum - b["pid"].jsNum
    }
  }

  static func procNames(_ list: JSON) -> String {
    list.array.map { $0["name"].jsText + ($0["count"].jsNum > 1 ? " x\($0["count"])" : "") }.joined(separator: " ")
  }

  static let WAIT_TEXT: [String: String] = ["permission": "a permission prompt", "idle": "your next message", "input": "an answer"]

  static func waitText(_ w: JSON) -> String { WAIT_TEXT[w["kind"].jsText] ?? "undefined" }

  static func cmdLine(_ c: JSON, _ pad: String) -> String {
    let use = c["count"].truthy ? "\(Format.size(c["mb"])), \(jsRound(c["cpu"].jsNum).js)% CPU (\(procNames(c["procs"])))" : "no process yet (it may wait for a permission prompt)"
    let h = c["headroom"]
    let via = h.truthy ? "headroom: \(h["type"]) (job \(h["jobId"]), \(h["state"]))" : "not through Headroom"
    return "\(pad)\"\(c["name"])\"  \(via)  running \(Format.roughSpan(c["ageS"])), \(use)\(c["loop"].truthy ? ", wait loop: only shells and sleep for over 2m" : "")"
  }

  static func subLine(_ s: JSON) -> String {
    let me = [s["model"], s["effort"]].filter(\.truthy).map(\.jsText).joined(separator: " ")
    let what = [s["agentType"], JSON.string(me)].filter(\.truthy).map(\.jsText).joined(separator: ", ")
    let active = s["lastActiveS"].isNull ? "activity unknown" : "last active \(Format.roughSpan(s["lastActiveS"])) ago"
    return "    subagent \"\(s["description"].or(s["id"]))\"\(what.isEmpty ? "" : " (\(what))")  \(active)\(s["quiet"].truthy ? ", quiet: nothing running" : "")"
  }

  public static func sessionLine(_ a: JSON) -> String {
    let subs = a["subagents"].array
    let quiet = subs.filter { $0["quiet"].truthy }.count
    let cmds = a["commands"].array.count + subs.reduce(0) { $0 + $1["commands"].array.count }
    let parts = [
      a["idle"].truthy ? "idle" : "\(cmds) command\(cmds == 1 ? "" : "s") running, \(subs.count) subagent\(subs.count == 1 ? "" : "s")\(quiet > 0 ? " (\(quiet) quiet)" : "")",
      a["waiting"].truthy ? "waiting for \(waitText(a["waiting"])) for \(Format.roughSpan(a["waiting"]["ageS"]))" : nil,
      a["loops"]["count"].truthy ? "\(a["loops"]["count"]) wait loop\(a["loops"]["count"].jsNum == 1 ? "" : "s")" : nil,
    ].compactMap { $0 }
    let title = a["title"].truthy
    return "\(title ? "\"\(a["title"])\"" : "\(a["kind"]) \(a["pid"])")\(a["project"].truthy ? " in \(a["project"])" : "")\(title ? " (\(a["kind"]) \(a["pid"]))" : ""): \(parts.joined(separator: ", "))"
  }

  static func agentsText(_ list: [JSON]) -> [String] {
    var lines = ["agents (Claude Code and Codex sessions, titled when the session has a title; their running commands by the name the agent gave them, subagents and what they run, other processes by name only):"]
    if list.isEmpty { return lines + ["  none"] }
    for a in list {
      let head = "\(a["kind"]) (pid \(a["pid"]))\(a["title"].truthy ? " \"\(a["title"])\"" : "")\(a["project"].truthy ? " in \(a["project"])" : "")"
      let t = a["totals"], procs = t["procs"].jsNum
      let tail = a["idle"].truthy ? ", idle" : "; \(t["procs"]) process\(procs == 1 ? "" : "es"), \(Format.size(t["mb"])), \(jsRound(t["cpu"].jsNum).js)% CPU\(a["spinning"].truthy ? ", \(a["spinning"]) spinning" : "")"
      lines.append("  \(head)  \(Format.roughSpan(a["ageS"])) old, \(Format.size(a["mb"]))\(tail)")
      var rows: [String] = []
      if a["waiting"].truthy { rows.append("    waiting for you: \(waitText(a["waiting"])), for \(Format.roughSpan(a["waiting"]["ageS"]))") }
      rows.append(contentsOf: a["commands"].array.map { cmdLine($0, "    ") })
      for s in a["subagents"].array {
        rows.append(subLine(s))
        if s["note"].truthy { rows.append("      note: \(Sessions.cutText(s["note"], 100) ?? "null")") }
        rows.append(contentsOf: s["commands"].array.map { cmdLine($0, "      ") })
      }
      let l = a["loops"]
      if l["count"].truthy { rows.append("    \(l["shell"])+sleep x\(l["count"]) waiting loop\(l["count"].jsNum == 1 ? "" : "s"), oldest \(Format.roughSpan(l["oldestS"]))") }
      for g in a["groups"].array {
        let h = g["headroom"]
        let via = h.truthy ? "  headroom: \(h["type"])\(h["label"].truthy ? " \"\(h["label"])\"" : "") (job \(h["jobId"]), \(h["state"]))" : ""
        rows.append("    \(g["name"])\(g["count"].jsNum > 1 ? " x\(g["count"])" : "")\(via)  \(Format.size(g["mb"])), \(jsRound(g["cpu"].jsNum).js)% CPU, oldest \(Format.roughSpan(g["oldestS"]))")
      }
      lines.append(contentsOf: rows.prefix(16))
      if rows.count > 16 { lines.append("    and \(rows.count - 16) more") }
    }
    return lines
  }

  public static func procsText(_ d: JSON) -> String {
    var lines = [d["summary"].jsText]
    lines.append("spinning (alive over 10 min, CPU time at least 80% of age: a full core the whole time):")
    let spinning = d["spinning"].array, loops = d["loops"].array, longLived = d["longLived"].array
    lines.append(contentsOf: spinning.isEmpty ? ["  none"] : spinning.map { "  \($0["name"]) (pid \($0["pid"]))  \(Format.span($0["ageS"])) old, \(Format.span($0["cpuS"])) CPU, \(Format.size($0["mb"]))" })
    lines.append("waiting loops (shells with a sleep child; a pile of these means forgotten wait loops):")
    lines.append(contentsOf: loops.isEmpty ? ["  none"] : loops.prefix(15).map { "  \($0["name"]) (pid \($0["pid"]))  \($0["sleeps"]) sleep\($0["sleeps"].jsNum == 1 ? "" : "s"), running \(Format.roughSpan($0["ageS"]))" })
    if loops.count > 15 { lines.append("  and \(loops.count - 15) more") }
    lines.append("long-lived node, cargo, rustc, postgres and shells (parent not launchd):")
    lines.append(contentsOf: longLived.isEmpty ? ["  none"] : longLived.map { "  \($0["name"]) (pid \($0["pid"]))  \(Format.span($0["ageS"])) old, \(Format.size($0["mb"]))" })
    if d["agents"].truthy { lines.append(contentsOf: agentsText(d["agents"].array)) }
    lines.append("Headroom only reports these; it stops nothing.")
    return lines.joined(separator: "\n")
  }
}

fileprivate func rx(_ source: String, _ flags: String = "") -> JSRegExp { try! JSRegExp(source, flags) }
