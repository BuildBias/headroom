import Foundation

public enum Holders {
  public static func memHolders(groups: [JSON] = [], rows: [JSON] = [], jobs: [JSON] = [], sessions: [JSON] = [], top: Int = Limits.HOLDERS["top"].asInt ?? 3) -> [JSON] {
    var byPid: [Double: JSON] = [:]
    for r in rows { byPid[r["pid"].jsNum] = r }
    var kids: [Double: [Double]] = [:]
    for r in rows where r["ppid"] != r["pid"] { kids[r["ppid"].jsNum, default: []].append(r["pid"].jsNum) }
    var headroom = Set<Double>()
    var todo = jobs.flatMap { [$0["pid"], $0["childPid"]] }.filter { $0.truthy && byPid[$0.jsNum] != nil }.map { $0.jsNum }
    while let p = todo.popLast() {
      if headroom.contains(p) { continue }
      headroom.insert(p)
      todo.append(contentsOf: kids[p] ?? [])
    }
    func kind(_ r: JSON?) -> String? { r.flatMap { Procs.AGENTS[Procs.cut($0["name"])] } }
    var rootOrder: [Double] = []
    var roots: [Double: JSON] = [:]
    for r in rows where kind(r) != nil && kind(byPid[r["ppid"].jsNum]) != kind(r) {
      let pid = r["pid"].jsNum
      if roots[pid] == nil { rootOrder.append(pid) }
      roots[pid] = r
    }
    var sessionOf: [Double: (JSON, JSON)] = [:]
    for pid in rootOrder {
      let root = roots[pid]!
      var chain = Set<Double>()
      var next = [root]
      while let r = next.popLast() {
        let p = r["pid"].jsNum
        if chain.contains(p) { continue }
        chain.insert(p)
        next.append(contentsOf: (kids[p] ?? []).compactMap { byPid[$0] }.filter { kind($0) == kind(root) })
      }
      let f = Procs.pickSession(sessions, chain)
      sessionOf[pid] = f.truthy ? (.string(f["sid"].jsText.jsSlice(0, 8)), f["project"]) : (.null, .null)
    }
    func clean(_ n: JSON) -> String { re("^-").replace(Procs.cut(n), "") }
    var headroomMB: [String: Double] = [:], ownedMB: [String: Double] = [:]
    var ownedOrder: [String] = []
    var owned: [String: JSON] = [:]
    for r in rows {
      let name = clean(r["name"])
      let mb = r["rssMB"].or(0).jsNum
      if headroom.contains(r["pid"].jsNum) { headroomMB[name, default: 0] += mb; continue }
      var q: JSON? = r
      var hop = 0
      while let x = q, roots[x["pid"].jsNum] == nil, hop < 64 { q = byPid[x["ppid"].jsNum]; hop += 1 }
      let s = q.flatMap { sessionOf[$0["pid"].jsNum] } ?? (.null, .null)
      let key = "\(name)\u{0}\(s.0.isNull ? "" : s.0.jsText)"
      var h = owned[key] ?? ["name": .string(name), "mb": 0, "session": s.0, "project": s.1]
      h["mb"] = .number(h["mb"].jsNum + mb)
      if owned[key] == nil { ownedOrder.append(key) }
      owned[key] = h
      ownedMB[name, default: 0] += mb
    }
    var totalOrder: [String] = []
    var total: [String: Double] = [:]
    for g in groups {
      let name = clean(g["name"])
      if total[name] == nil { totalOrder.append(name) }
      total[name, default: 0] += g["mb"].or(0).jsNum
    }
    var out = ownedOrder.map { owned[$0]! }
    for name in totalOrder {
      let rest = total[name]! - (headroomMB[name] ?? 0) - (ownedMB[name] ?? 0)
      if rest > 0 { out.append(["name": .string(name), "mb": .number(rest), "session": .null, "project": .null]) }
    }
    let sorted = jsSort(out.filter { $0["mb"].jsNum > 0 }) { a, b in
      let d = b["mb"].jsNum - a["mb"].jsNum
      return d != 0 && !d.isNaN ? d : localeCompare(a["name"].jsText, b["name"].jsText)
    }
    return Array(sorted.prefix(max(0, top)))
  }

  private static let lock = NSLock()
  nonisolated(unsafe) private static var cache: (key: String, list: [JSON])? = nil

  private static func text(_ v: JSON) -> String { v.isNull ? "undefined" : v.jsText }

  public static func holdersFor(_ result: JSON, _ jobs: [JSON], _ dir: String) -> [JSON] {
    let key = "\(text(result["at"]))\u{0}\(dir)\u{0}\(jobs.map { "\(text($0["pid"])):\(text($0["childPid"]))" }.joined(separator: ","))"
    lock.lock()
    let hit = cache
    lock.unlock()
    if let hit, hit.key == key { return hit.list }
    let r = result["readings"]
    let rows = r["agentProcs"].asArray ?? []
    let live = Set(rows.map { $0["pid"].jsNum })
    let at = result["at"].asString.flatMap(parseISO) ?? nowMs()
    let sessions = rows.isEmpty ? [] : Sessions.sessionFacts(dir, live: { live.contains($0) }, now: at)
    let list = memHolders(groups: r["processes"]["groups"]["memory"].asArray ?? [], rows: rows, jobs: jobs, sessions: sessions)
    lock.lock()
    cache = (key, list)
    lock.unlock()
    return list
  }

  public static func memoryHeld(_ decision: JSON) -> Bool {
    decision["need"].entries.contains { $0.value["resource"].asString == "memory" }
  }
}
