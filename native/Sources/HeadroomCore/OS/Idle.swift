import Foundation

public enum Idle {
  public static let TELL_DIR = "tell"
  static let SID = re("^[A-Za-z0-9_-]{1,64}$")
  static let SCHEMA = """
CREATE TABLE IF NOT EXISTS idle (pid INTEGER PRIMARY KEY, start INTEGER NOT NULL, cpu_s REAL NOT NULL, since INTEGER NOT NULL, listen INTEGER);
CREATE TABLE IF NOT EXISTS told (sid TEXT NOT NULL, pid INTEGER NOT NULL, start INTEGER NOT NULL, at INTEGER NOT NULL, PRIMARY KEY (sid, pid, start));
"""

  static func ensure(_ db: Database) throws { try db.exec(SCHEMA) }

  public static func idleLimit(_ name: String, _ project: JSON, estimates: JSON = .null, types: TypeSet, queue q: JSON) -> Double {
    let t = Types.locate(name, types)?.type ?? types.other
    let e: JSON = estimates.truthy ? Estimate.estimateOf(estimates, t.name, project) : .null
    let usual = e["first"].truthy ? t.minutes : e["usualMinutes"].or(e["minutes"]).asDouble ?? t.minutes
    return max(q["overdueMinSeconds"].jsNum, q["overdueFactor"].jsNum * usual * 60)
  }

  public static func limitFn(_ limits: JSON, _ types: TypeSet, _ estimates: JSON = .null) -> (String, JSON) -> Double {
    { name, project in idleLimit(name, project, estimates: estimates, types: types, queue: limits["queue"]) }
  }

  public struct Info: Equatable {
    public var start: Double
    public var idleS: Double
    public var listen: Double?
  }

  public static func track(_ db: Database, _ rows: [JSON], _ at: Double) throws -> [Double: Info] {
    try ensure(db)
    let atS = at / 1000
    var old: [Double: JSON] = [:]
    for r in try db.prepare("SELECT pid, start, cpu_s AS cpuS, since, listen FROM idle").all() { old[r["pid"].jsNum] = r }
    var out: [Double: Info] = [:]
    try db.tx {
      try db.exec("DELETE FROM idle")
      let put = try db.prepare("INSERT OR REPLACE INTO idle (pid, start, cpu_s, since, listen) VALUES (?, ?, ?, ?, ?)")
      for r in rows {
        guard let ageS = r["ageS"].asDouble, let cpuS = r["cpuS"].asDouble, Procs.AGENTS[Procs.cut(r["name"])] == nil else { continue }
        let pid = r["pid"].jsNum
        let seen = jsRound(atS - ageS)
        let o = old[pid]
        let same = o != nil && abs(o!["start"].jsNum - seen) <= 2
        let start = same ? o!["start"].jsNum : seen
        let since = same && o!["cpuS"].asDouble == cpuS ? o!["since"].jsNum : cpuS == 0 ? start * 1000 : at
        let listen: JSON = same ? o!["listen"] : .null
        try put.run(.number(pid), .number(start), .number(cpuS), .number(since), listen)
        out[pid] = Info(start: start, idleS: max(0, jsRound((at - since) / 1000)), listen: listen.asDouble)
      }
    }
    return out
  }

  public static func parseListen(_ text: String?) -> [Double] {
    var seen = Set<Double>(), out: [Double] = []
    for l in (text ?? "").components(separatedBy: "\n") where re("^p\\d+$").test(l) {
      let p = JSON.string(l.jsSlice(1)).jsNum
      if seen.insert(p).inserted { out.append(p) }
    }
    return out
  }

  public static func listening(_ pids: [Double]) -> Set<Double>? {
    if pids.isEmpty { return [] }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
    p.arguments = ["-nP", "-a", "-p", pids.map { jsNumber($0) }.joined(separator: ","), "-iTCP", "-sTCP:LISTEN", "-Fp"]
    var env = Env.current
    env["LC_ALL"] = "C"
    p.environment = env
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    var data = Data()
    let g = DispatchGroup()
    g.enter()
    DispatchQueue.global().async { data = out.fileHandleForReading.readDataToEndOfFile(); g.leave() }
    let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 3, execute: timer)
    g.wait()
    p.waitUntilExit()
    timer.cancel()
    let text = String(decoding: data, as: UTF8.self)
    let ok = p.terminationReason == .exit && (p.terminationStatus == 0 || (p.terminationStatus == 1 && text.jsTrim.isEmpty))
    return ok ? Set(parseListen(text)) : nil
  }

  public static func idleRows(_ db: Database, _ rows: [JSON], _ at: Double, _ limits: JSON, look: ([Double]) -> Set<Double>? = listening) throws -> [JSON] {
    var info = try track(db, rows, at)
    let ask = info.filter { $0.value.listen == nil && $0.value.idleS >= limits["queue"]["overdueMinSeconds"].jsNum }.keys.sorted()
    if !ask.isEmpty, let on = look(ask) {
      let set = try db.prepare("UPDATE idle SET listen = ? WHERE pid = ?")
      for pid in ask {
        let v: Double = on.contains(pid) ? 1 : 0
        try set.run(.number(v), .number(pid))
        info[pid]!.listen = v
      }
    }
    return rows.map { r in
      guard let x = info[r["pid"].jsNum] else { return r }
      var o = r
      o["start"] = .number(x.start)
      o["idleS"] = .number(x.idleS)
      o["listen"] = .bool(x.listen == 1)
      return o
    }
  }

  static let unsafeName = re("[^\\w.+-]", "g")

  nonisolated(unsafe) static var daemonCache: [Double: Bool] = [:]
  static let daemonLock = NSLock()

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
    let v = (args(pid) ?? "").contains("--daemon")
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
    public var jobs: [JSON]
    public var sessions: () -> [JSON]
    public var estimates: () -> JSON
    public var types: TypeSet
    public var limits: JSON
    public var at: Double
    public var dir: String
    public init(rows: [JSON], jobs: [JSON] = [], sessions: @escaping () -> [JSON], estimates: @escaping () -> JSON, types: TypeSet, limits: JSON, at: Double, dir: String) {
      self.rows = rows
      self.jobs = jobs
      self.sessions = sessions
      self.estimates = estimates
      self.types = types
      self.limits = limits
      self.at = at
      self.dir = dir
    }
  }

  static let sidOfRe = re("^[A-Za-z0-9_-]+")
  static let subFileRe = re("^([A-Za-z0-9_-]{1,64})@([A-Za-z0-9_-]{1,80})$")

  static func handBack(_ dir: String, _ files: [String]) {
    for f in files {
      guard let m = subFileRe.exec(f), Tell.stopped(dir, m[1]!, m[2]!) else { continue }
      let from = joinPath(dir, TELL_DIR, f), moving = "\(from).\(getpid())"
      guard rename(from, moving) == 0 else { continue }
      for l in (readText(moving) ?? "").components(separatedBy: "\n") where !l.isEmpty { try? Tell.append(joinPath(dir, TELL_DIR, m[1]!), l) }
      unlink(moving)
    }
  }

  public static func tellIdle(_ db: Database, _ c: TellCtx) throws -> [JSON] {
    try ensure(db)
    let floor = c.limits["queue"]["overdueMinSeconds"].jsNum
    var toldAt: [Double: [Double]] = [:]
    for r in try db.prepare("SELECT pid, start FROM told").all() { toldAt[r["pid"].jsNum, default: []].append(r["start"].jsNum) }
    let slack = c.limits["queue"]["pollSeconds"].jsNum
    func startOf(_ r: JSON) -> Double { r["start"].asDouble ?? jsRound(c.at / 1000 - r["ageS"].jsNum) }
    func wasTold(_ pid: JSON, _ start: Double) -> Bool { (toldAt[pid.jsNum] ?? []).contains { abs($0 - start) <= slack } }
    let rooted = shellRooted(c.rows)
    let fresh = c.rows.filter { r in
      r["idleS"].jsNum >= floor && !r["listen"].truthy && !Procs.SHELLS.contains(Procs.cut(r["name"])) && !wasTold(r["pid"], startOf(r)) && !isDaemon(r["pid"].jsNum) && rooted(r)
    }
    let live = Set(c.rows.map { $0["pid"].jsNum })
    for r in try db.prepare("SELECT pid FROM told").all() where !live.contains(r["pid"].jsNum) {
      try db.prepare("DELETE FROM told WHERE pid = ?").run(r["pid"])
    }
    let tellDir = joinPath(c.dir, TELL_DIR)
    let files = (try? FileManager.default.contentsOfDirectory(atPath: tellDir)) ?? []
    if fresh.isEmpty && files.isEmpty { return [] }
    let known = c.sessions()
    let sids = Set(known.map { $0["sid"].jsText })
    for f in files where !sids.contains(sidOfRe.exec(f)?[0] ?? "") { try? FileManager.default.removeItem(atPath: joinPath(tellDir, f)) }
    handBack(c.dir, files)
    if fresh.isEmpty { return [] }
    let list = Procs.agents(c.rows, c.jobs, at: c.at, sessions: known, idleLimit: limitFn(c.limits, c.types, c.estimates()))
    var out: [JSON] = []
    let add = try db.prepare("INSERT OR IGNORE INTO told (sid, pid, start, at) VALUES (?, ?, ?, ?)")
    for a in list where !a["ended"].truthy {
      for x in a["idleLeft"].array {
        guard let sid = x["sid"].asString, SID.test(sid) else { continue }
        let start = startOf(x)
        if wasTold(x["pid"], start) { continue }
        if try add.run(.string(sid), x["pid"], .number(start), .number(c.at)).changes == 0 { continue }
        toldAt[x["pid"].jsNum, default: []].append(start)
        try mkdirp(tellDir)
        let line = tellLine(x)
        let path = joinPath(tellDir, sid)
        if let h = FileHandle(forWritingAtPath: path) {
          h.seekToEndOfFile()
          h.write(Data((line + "\n").utf8))
          h.closeFile()
        } else {
          try writeText(path, line + "\n")
        }
        out.append(["sid": .string(sid), "line": .string(line)])
      }
    }
    return out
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
