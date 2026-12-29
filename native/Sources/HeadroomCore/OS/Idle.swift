import Foundation

public enum Idle {
  public static let TELL_DIR = "tell"
  static let SID = re("^[A-Za-z0-9_-]{1,64}$")
  static let SCHEMA = """
CREATE TABLE IF NOT EXISTS idle (pid INTEGER PRIMARY KEY, start INTEGER NOT NULL, cpu_s REAL NOT NULL, since INTEGER NOT NULL, listen INTEGER, calm INTEGER);
CREATE TABLE IF NOT EXISTS told (sid TEXT NOT NULL, pid INTEGER NOT NULL, start INTEGER NOT NULL, at INTEGER NOT NULL, PRIMARY KEY (sid, pid, start));
"""

  static func ensure(_ db: Database) throws {
    try db.exec(SCHEMA)
    if (try? db.prepare("SELECT calm FROM idle")) == nil { try db.exec("ALTER TABLE idle ADD COLUMN calm INTEGER") }
  }

  public static func idleLimit(_ name: String, _ project: JSON, estimates: JSON = .null, types: TypeSet, queue q: JSON) -> Double {
    let t = Types.locate(name, types)?.type ?? types.other
    let e: JSON = estimates.truthy ? Estimate.estimateOf(estimates, t.name, project) : .null
    let usual = e["first"].truthy ? t.minutes : e["usualMinutes"].or(e["minutes"]).asDouble ?? t.minutes
    return max(q["overdueMinSeconds"].jsNum, q["overdueFactor"].jsNum * usual * 60)
  }

  public static func limitFn(_ limits: JSON, _ types: TypeSet, _ estimates: JSON = .null) -> (String, JSON) -> Double {
    { name, project in idleLimit(name, project, estimates: estimates, types: types, queue: limits["queue"]) }
  }

  public struct Memory {
    struct Kept: Equatable { var start: Double, cpuS: Double, since: Double, ports: [Int] = [], used = 0.0, calmAt: Double? = nil, isCalm = false }

    var known: [Double: Kept] = [:]
    public init() {}

    public init(_ db: Database) throws {
      try ensure(db)
      for r in try db.prepare("SELECT pid, start, cpu_s AS cpuS, since, calm FROM idle").all() {
        known[r["pid"].jsNum] = Kept(start: r["start"].jsNum, cpuS: r["cpuS"].jsNum, since: r["since"].jsNum, isCalm: r["calm"].truthy)
      }
    }

    mutating func track(_ rows: [JSON], _ at: Double, calm calmS: Double) {
      let old = known
      var up: [Double: Double] = [:], used: [(Double, Double)] = []
      known = [:]
      for r in rows {
        guard let ageS = r["ageS"].asDouble, let cpuS = r["cpuS"].asDouble, Procs.AGENTS[Procs.cut(r["name"])] == nil else { continue }
        let pid = r["pid"].jsNum, seen = jsRound(at / 1000 - ageS)
        let o = old[pid].flatMap { abs($0.start - seen) <= 2 ? $0 : nil }, start = o?.start ?? seen
        known[pid] = Kept(start: start, cpuS: cpuS, since: o.flatMap { $0.cpuS == cpuS ? $0.since : nil } ?? (cpuS == 0 ? start * 1000 : at), used: o?.used ?? 0, calmAt: o?.calmAt ?? at, isCalm: o?.isCalm ?? false)
        up[pid] = r["ppid"].jsNum
        if case let more = cpuS - (o?.cpuS ?? (old.isEmpty ? cpuS : 0)), more > 0 { used.append((pid, more)) }
      }
      for (pid, more) in used {
        var p = pid, hop = 0
        while known[p] != nil, hop < 64 { (known[p]!.used, p, hop) = (known[p]!.used + more, up[p]!, hop + 1) }
      }
      for (pid, k) in known {
        if k.used >= 1 { (known[pid]!.used, known[pid]!.calmAt) = (0, at) }
        else if at - k.calmAt! >= calmS * 1000 { known[pid]!.isCalm = true }
      }
    }

    mutating func mark(_ rows: [JSON], _ at: Double, _ limits: JSON, ports: (Double) -> [Int] = listening) -> [JSON] {
      track(rows, at, calm: limits["queue"]["stallSeconds"].jsNum)
      return rows.map { r in
        guard var k = known[r["pid"].jsNum] else { return r }
        if r["name"].asString != "headroom" { k.ports = ports(r["pid"].jsNum) }
        known[r["pid"].jsNum] = k
        var o = r
        (o["start"], o["idleS"], o["listen"]) = (.number(k.start), .number(max(0, jsRound((at - k.since) / 1000))), .bool(!k.ports.isEmpty))
        if !k.ports.isEmpty { o["ports"] = JSON(k.ports) }
        if k.isCalm { o["calm"] = true }
        return o
      }
    }

    func save(_ db: Database) throws {
      try ensure(db)
      try db.tx {
        try db.exec("DELETE FROM idle")
        let put = try db.prepare("INSERT OR REPLACE INTO idle (pid, start, cpu_s, since, listen, calm) VALUES (?, ?, ?, ?, ?, ?)")
        for (pid, k) in known { try put.run(.number(pid), .number(k.start), .number(k.cpuS), .number(k.since), k.ports.isEmpty ? 0 : 1, k.isCalm ? 1 : 0) }
      }
    }
  }

  public static func listening(_ pid: Double) -> [Int] { Native.ports(pid_t(pid)) }

  public static func idleRows(_ db: Database, _ rows: [JSON], _ at: Double, _ limits: JSON, ports: (Double) -> [Int] = listening) throws -> [JSON] {
    var m = try Memory(db)
    defer { try? m.save(db) }
    return m.mark(rows, at, limits, ports: ports)
  }

  static let unsafeName = re("[^\\w.+-]", "g")

  nonisolated(unsafe) static var daemonCache: [Double: Bool] = [:]
  static let daemonLock = NSLock()

  static func forget(except pids: Set<Double>) {
    daemonLock.lock()
    defer { daemonLock.unlock() }
    daemonCache = daemonCache.filter { pids.contains($0.key) }
  }

  public static func argsText(_ pid: Double) -> String? {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, Int32(pid)]
    var size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var buf = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 4 else { return nil }
    return String(decoding: buf[4..<size].map { $0 == 0 ? 32 : $0 }, as: UTF8.self)
  }

  public static func isDaemon(_ pid: Double, args: (Double) -> String? = argsText) -> Bool {
    daemonLock.lock()
    defer { daemonLock.unlock() }
    if let v = daemonCache[pid] { return v }
    let text = args(pid) ?? "", v = text.contains("--daemon") || text.contains(" hook \(Wait.DOOR)")
    daemonCache[pid] = v
    return v
  }

  public static func tellLine(_ x: JSON) -> String {
    "headroom: your leftover \(unsafeName.replace(x["name"].jsText, "?").jsSlice(0, 40)) (pid \(x["pid"])) idle \(Format.span(x["idleS"])); stop it if it's yours"
  }

  static func shellRooted(_ rows: [JSON]) -> (JSON) -> Bool {
    var byPid: [Double: JSON] = [:]
    for r in rows { byPid[r["pid"].jsNum] = r }
    return { r in
      var p: JSON? = r
      var hop = 0
      while let cur = p, hop < 64 {
        guard let up = byPid[cur["ppid"].jsNum] else { return false }
        if Procs.AGENTS[Procs.cut(up["name"])] != nil { return Procs.SHELLS.contains(Procs.cut(cur["name"])) }
        p = up
        hop += 1
      }
      return false
    }
  }

  public struct TellCtx {
    public var rows: [JSON]
    public var sessions: () -> [JSON]
    public var agents: ([JSON]) -> [JSON]
    public var limits: JSON
    public var at: Double
    public var dir: String

    public init(rows: [JSON], sessions: @escaping () -> [JSON], agents: @escaping ([JSON]) -> [JSON], limits: JSON, at: Double, dir: String) {
      self.rows = rows
      self.sessions = sessions
      self.agents = agents
      self.limits = limits
      self.at = at
      self.dir = dir
    }

    public init(rows: [JSON], jobs: [JSON] = [], sessions: @escaping () -> [JSON], estimates: @escaping () -> JSON, types: TypeSet, limits: JSON, at: Double, dir: String) {
      self.init(rows: rows, sessions: sessions, agents: { Procs.agents(rows, jobs, at: at, sessions: $0, idleLimit: limitFn(limits, types, estimates())) }, limits: limits, at: at, dir: dir)
    }
  }

  public struct Tells {
    var gone: [JSON] = [], list: [(sid: String, pid: JSON, start: Double, line: String)] = [], at = 0.0
    public var isEmpty: Bool { gone.isEmpty && list.isEmpty }
  }

  static let sidOfRe = re("^[A-Za-z0-9_-]+")
  static let subFileRe = re("^([A-Za-z0-9_-]{1,64})@([A-Za-z0-9_-]{1,80})$")

  static func handBack(_ dir: String, _ files: [String]) {
    for f in files {
      guard let m = subFileRe.exec(f), Tell.stopped(dir, m[1]!, m[2]!) else { continue }
      Tell.handBack(dir, m[1]!, m[2]!)
    }
  }

  static func left(_ db: Database, _ c: TellCtx) throws -> Tells {
    let floor = c.limits["queue"]["overdueMinSeconds"].jsNum
    var toldAt: [Double: [Double]] = [:]
    for r in (try? db.prepare("SELECT pid, start FROM told").all()) ?? [] { toldAt[r["pid"].jsNum, default: []].append(r["start"].jsNum) }
    let slack = c.limits["queue"]["pollSeconds"].jsNum
    func startOf(_ r: JSON) -> Double { r["start"].asDouble ?? jsRound(c.at / 1000 - r["ageS"].jsNum) }
    func wasTold(_ pid: JSON, _ start: Double) -> Bool { (toldAt[pid.jsNum] ?? []).contains { abs($0 - start) <= slack } }
    let idle = c.rows.filter { r in
      r["idleS"].jsNum >= floor && !r["listen"].truthy && !Procs.SHELLS.contains(Procs.cut(r["name"])) && !wasTold(r["pid"], startOf(r)) && !isDaemon(r["pid"].jsNum)
    }
    let fresh = idle.isEmpty ? [] : idle.filter(shellRooted(c.rows))
    let live = Set(c.rows.map { $0["pid"].jsNum })
    var out = Tells(gone: toldAt.keys.filter { !live.contains($0) }.map { .number($0) }, at: c.at)
    let tellDir = joinPath(c.dir, TELL_DIR)
    let files = (try? FileManager.default.contentsOfDirectory(atPath: tellDir)) ?? []
    if fresh.isEmpty && files.isEmpty { return out }
    let known = c.sessions()
    let sids = Set(known.map { $0["sid"].jsText })
    for f in files where !sids.contains(sidOfRe.exec(f)?[0] ?? "") { try? FileManager.default.removeItem(atPath: joinPath(tellDir, f)) }
    handBack(c.dir, files)
    if fresh.isEmpty { return out }
    for a in c.agents(known) where !a["ended"].truthy {
      for x in a["idleLeft"].array {
        guard let sid = x["sid"].asString, SID.test(sid), case let start = startOf(x), !wasTold(x["pid"], start) else { continue }
        toldAt[x["pid"].jsNum, default: []].append(start)
        out.list.append((sid, x["pid"], start, tellLine(x)))
      }
    }
    return out
  }

  @discardableResult
  static func say(_ db: Database, _ t: Tells) throws -> [JSON] {
    try ensure(db)
    for pid in t.gone { try db.prepare("DELETE FROM told WHERE pid = ?").run(pid) }
    let add = try db.prepare("INSERT OR IGNORE INTO told (sid, pid, start, at) VALUES (?, ?, ?, ?)")
    return try t.list.compactMap { x in
      if try add.run(.string(x.sid), x.pid, .number(x.start), .number(t.at)).changes == 0 { return nil }
      try mkdirp(joinPath(db.dir, TELL_DIR))
      try Tell.append(joinPath(db.dir, TELL_DIR, x.sid), x.line)
      return ["sid": .string(x.sid), "line": .string(x.line)]
    }
  }

  public static func idleText(_ list: [JSON], _ q: JSON) -> [String] {
    let items = list.flatMap { a in a["idleLeft"].array.map { (a, $0) } }
    let lines = ["idle leftovers (in an agent's tree, outside its running commands, no CPU used for \(q["overdueFactor"])x their type's usual time, at least \(Format.span(q["overdueMinSeconds"])); not servers listening on a TCP port):"]
    if items.isEmpty { return lines + ["  none"] }
    return lines + items.map { a, x in
      "  \(x["name"]) (pid \(x["pid"]))  idle \(Format.span(x["idleS"]))\(x["count"].jsNum > 1 ? ", \(x["count"]) processes" : ""), \(a["title"].truthy ? "\"\(a["title"])\"" : "\(a["kind"]) \(a["pid"])"); to stop it: kill \(x["pid"])"
    }
  }
}
