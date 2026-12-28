import Foundation
import SQLite3

public enum Store {
  public static let CMD_LEN = 512
  static let SCHEMA = """
CREATE TABLE IF NOT EXISTS jobs (
  id INTEGER PRIMARY KEY, state TEXT NOT NULL, type TEXT NOT NULL, heavy INTEGER NOT NULL, label TEXT, project TEXT, session TEXT,
  cmd TEXT, priority INTEGER NOT NULL DEFAULT 0, forced INTEGER NOT NULL DEFAULT 0, pid INTEGER NOT NULL, child_pid INTEGER,
  arrived_at INTEGER NOT NULL, started_at INTEGER, heartbeat INTEGER NOT NULL, free_before REAL, peak_mb REAL, cpu_s REAL);
CREATE TABLE IF NOT EXISTS ledger (
  id INTEGER PRIMARY KEY, type TEXT NOT NULL, label TEXT, project TEXT, session TEXT, cmd TEXT, forced INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL, waited_s REAL, duration_s REAL, peak_mb REAL, cpu_s REAL, disk_mb REAL, exit_code INTEGER,
  started_at TEXT, ended_at TEXT);
CREATE INDEX IF NOT EXISTS ledger_type ON ledger (type, id);
CREATE TABLE IF NOT EXISTS readings (at INTEGER PRIMARY KEY, free_gb REAL, memory_free REAL, verdict TEXT, reasons TEXT);
CREATE TABLE IF NOT EXISTS latest (id INTEGER PRIMARY KEY, at INTEGER NOT NULL, claimed INTEGER, data TEXT);
CREATE TABLE IF NOT EXISTS notes (id INTEGER PRIMARY KEY, project TEXT, session TEXT, text TEXT NOT NULL, created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS hints (id INTEGER PRIMARY KEY, session TEXT, key TEXT NOT NULL, description TEXT NOT NULL, at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS hints_key ON hints (key, at);
CREATE TABLE IF NOT EXISTS cmdpeaks (id TEXT PRIMARY KEY, session TEXT, peak_mb REAL, peak_cpu REAL, seen_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS subwork (
  agent_id TEXT PRIMARY KEY, session TEXT, description TEXT, agent_type TEXT, model TEXT, effort TEXT, brief TEXT, notes TEXT, report TEXT,
  handed INTEGER NOT NULL DEFAULT 0, started_at INTEGER, ended_at INTEGER, updated_at INTEGER NOT NULL, checked_at INTEGER, byte_offset INTEGER NOT NULL DEFAULT 0,
  ino INTEGER, mtime REAL);
CREATE INDEX IF NOT EXISTS subwork_updated ON subwork (updated_at);
CREATE TABLE IF NOT EXISTS memhist (at INTEGER PRIMARY KEY, free_pct REAL, swap_mb REAL, swapouts INTEGER, pageouts INTEGER, pressure INTEGER);
CREATE TABLE IF NOT EXISTS shadow (
  job_id INTEGER NOT NULL, arrived_at INTEGER NOT NULL, variant TEXT NOT NULL, at INTEGER NOT NULL, room_mb REAL, est_mb REAL, real_est_mb REAL,
  type TEXT, project TEXT, kind TEXT, PRIMARY KEY (job_id, arrived_at, variant));
CREATE INDEX IF NOT EXISTS shadow_at ON shadow (at);
CREATE TABLE IF NOT EXISTS commands (id INTEGER PRIMARY KEY, key TEXT NOT NULL UNIQUE, dir TEXT NOT NULL, command TEXT NOT NULL);
"""

  static let ADDED: [(String, [(String, String)])] = [
    ("jobs", [("tmp_dir", "TEXT"), ("quiet_s", "REAL"), ("queue_wait_s", "REAL"), ("pid_start", "REAL"), ("child_start", "REAL"), ("beat_every", "REAL"), ("beat_gap", "REAL"), ("foot_mb", "REAL"), ("agent", "TEXT"), ("bg", "INTEGER"), ("cmd_key", "TEXT")]),
    ("readings", [("load_per_core", "REAL")]),
    ("ledger", [
      ("disk_peak_mb", "REAL"), ("disk_peak_swap_mb", "REAL"), ("swap_grew_mb", "REAL"), ("tmp_left_mb", "REAL"), ("tmp_files", "INTEGER"), ("tmp_at_least", "INTEGER"),
      ("tmp_state", "TEXT"), ("tmp_path", "TEXT"), ("cwd_grew_mb", "REAL"), ("watch_grew", "TEXT"), ("load_start", "REAL"), ("load_avg", "REAL"), ("cores_used", "REAL"),
      ("quiet_max_s", "REAL"), ("signal", "TEXT"), ("pgid", "INTEGER"), ("est_minutes", "REAL"), ("est_mem_mb", "REAL"), ("est_basis", "TEXT"), ("measure_ms", "TEXT"),
      ("left_alive", "INTEGER"), ("left_procs", "TEXT"), ("overdue", "INTEGER"), ("stopped_by", "TEXT"), ("instant_fail", "INTEGER"), ("job_id", "INTEGER"), ("job_arrived_at", "INTEGER"),
      ("mem_basis", "TEXT"), ("cmd_key", "TEXT"),
    ]),
    ("memhist", [("avail_mb", "REAL"), ("onset_mb", "REAL")]),
    ("cmdpeaks", [("headroom", "INTEGER")]),
  ]

  public static let FIELDS: [(String, String)] = [
    ("diskPeakMB", "disk_peak_mb"), ("diskPeakSwapMB", "disk_peak_swap_mb"), ("swapGrewMB", "swap_grew_mb"), ("tmpLeftMB", "tmp_left_mb"), ("tmpFiles", "tmp_files"),
    ("tmpAtLeast", "tmp_at_least"), ("tmpState", "tmp_state"), ("tmpPath", "tmp_path"), ("cwdGrewMB", "cwd_grew_mb"), ("watchGrew", "watch_grew"), ("loadStart", "load_start"),
    ("loadAvg", "load_avg"), ("coresUsed", "cores_used"), ("quietMaxS", "quiet_max_s"), ("signal", "signal"), ("pgid", "pgid"), ("estMinutes", "est_minutes"),
    ("estMemMB", "est_mem_mb"), ("estBasis", "est_basis"), ("measureMs", "measure_ms"), ("leftAlive", "left_alive"), ("leftProcs", "left_procs"), ("overdue", "overdue"), ("stoppedBy", "stopped_by"),
    ("instantFail", "instant_fail"), ("jobId", "job_id"), ("jobArrivedAt", "job_arrived_at"), ("memBasis", "mem_basis"), ("cmdKey", "cmd_key"),
  ]

  static func addColumns(_ db: Database) throws {
    for (table, cols) in ADDED {
      let have = Set(try db.prepare("PRAGMA table_info(\(table))").all().map { $0["name"].jsText })
      for (name, kind) in cols where !have.contains(name) {
        do {
          try db.exec("ALTER TABLE \(table) ADD COLUMN \(name) \(kind)")
        } catch let e as SQLiteError {
          if !e.message.contains("duplicate column") { throw e }
        }
      }
    }
  }

  public static func stateDir(_ env: [String: String] = Env.current) -> String { Paths.stateDir(env) }
  public static func wakeFile(_ dir: String) -> String { joinPath(dir, "wake") }

  public static func wake(_ dir: String) {
    let f = wakeFile(dir)
    let fd = Darwin.open(f, O_WRONLY | O_CREAT, 0o644)
    if fd >= 0 { close(fd) }
    utimes(f, nil)
  }

  public static func tmpRoot(_ env: [String: String] = Env.current) -> String {
    Env.get("HEADROOM_TMP_ROOT", env) ?? joinPath(osTmpdir(env), "headroom")
  }
  public static func legacyTmpRoot(_ dir: String) -> String { joinPath(dir, "tmp") }

  public static func osTmpdir(_ env: [String: String] = Env.current) -> String {
    var p = Env.get("TMPDIR", env) ?? Env.get("TMP", env) ?? Env.get("TEMP", env) ?? "/tmp"
    if p.count > 1 && p.hasSuffix("/") { p.removeLast() }
    return p
  }

  public static let BUSY_MS: Double = 5000
  public static let BEAT_K: Double = 2

  public static func open(_ dir: String = Paths.stateDir(), busyMs: Int = Int(BUSY_MS)) throws -> Database {
    try mkdirp(dir)
    let db = try Database(path: joinPath(dir, "headroom.db"))
    try db.exec("PRAGMA busy_timeout = \(busyMs)")
    let until = nowMs() + Double(max(busyMs, 1000))
    try busyRetry(until) { try db.exec("PRAGMA journal_mode = WAL") }
    try db.exec("PRAGMA synchronous = NORMAL")
    if !isReady(db) {
      try busyRetry(until) { try db.exec(SCHEMA) }
      try busyRetry(until) { try addColumns(db) }
    }
    db.dir = dir
    return db
  }

  static func isReady(_ db: Database) -> Bool {
    let added = ADDED.map { table, cols in "SELECT \(cols.map(\.0).joined(separator: ", ")) FROM \(table)" }
    return (added + ["SELECT 1 FROM latest, notes, hints, subwork, shadow, commands"]).allSatisfy { (try? db.prepare($0)) != nil }
  }

  static func busyRetry(_ until: Double, _ fn: () throws -> Void) throws {
    while true {
      do {
        return try fn()
      } catch let e as SQLiteError where [SQLITE_BUSY, SQLITE_LOCKED].contains(e.code & 0xff) && nowMs() < until {
        usleep(useconds_t(10000 + arc4random_uniform(20000)))
      }
    }
  }

  public static func tx<T>(_ db: Database, _ fn: () throws -> T) throws -> T { try db.tx(fn) }

  public static func verdictLine(_ v: JSON) -> String {
    let reasons = v["reasons"].array
    return v["verdict"].jsText + (reasons.isEmpty ? "" : ": " + reasons.map(\.jsText).joined(separator: "; "))
  }

  static func writeLast(_ dir: String, _ result: JSON) throws {
    try writeAtomic(joinPath(dir, "last.txt"), "\(result["at"]) \(verdictLine(result))\n")
  }

  static func takeReading(_ dir: String, _ net: Bool, _ env: [String: String] = Env.current) throws -> (readings: JSON, errors: JSON) {
    guard let fake = Env.get("HEADROOM_FAKE_READING", env) else { return Read.readAll(dir: dir, net: net) }
    guard let text = readText(fake) else { throw JSONError(message: "ENOENT: no such file or directory, open '\(fake)'") }
    let j = try JSON.parse(text)
    return (j.has("readings") ? j["readings"] : j, j.has("errors") ? j["errors"] : .emptyObject)
  }

  public static func saveMemory(_ db: Database, _ t: Double, _ m: JSON, keepMs: Double = Limits.MEMORY_HISTORY["keepDays"].jsNum * 86400000) throws {
    if !m.truthy { return }
    try db.tx {
      let prev = try db.prepare("SELECT at, swapouts, avail_mb FROM memhist WHERE at < ? ORDER BY at DESC LIMIT 2").all(.number(t))
      let onset = Shadow.onsetMB(prev.reversed() + [["at": .number(t), "swapouts": m["swapouts"], "avail_mb": m["availableMB"]]])
      try db.prepare("INSERT OR REPLACE INTO memhist (at, free_pct, swap_mb, swapouts, pageouts, pressure, avail_mb, onset_mb) VALUES (?, ?, ?, ?, ?, ?, ?, ?)")
        .run(.number(t), m["freePercent"], m["swapUsedMB"], m["swapouts"], m["pageouts"], m["pressureLevel"], m["availableMB"], onset)
      try db.prepare("DELETE FROM memhist WHERE at < ?").run(.number(t - keepMs))
    }
  }

  public static func sampleMemory(_ db: Database, _ t: Double, every: Double, env: [String: String] = Env.current) {
    guard let last = try? db.prepare("SELECT MAX(at) AS at FROM memhist").get()?["at"], last.isNull || t - last.jsNum >= every else { return }
    var m = Native.memory()
    if let fake = Env.get("HEADROOM_FAKE_READING", env) {
      guard let text = readText(fake), let j = try? JSON.parse(text) else { return }
      m = (j.has("readings") ? j["readings"] : j)["memory"]
    }
    try? saveMemory(db, t, m)
  }

  static func onsets(_ db: Database, _ t: Double, after: Double = 0) throws -> [JSON] {
    try db.prepare("SELECT at, onset_mb FROM memhist WHERE onset_mb IS NOT NULL AND at >= ?").all(.number(max(after, t - Limits.MEMORY_HISTORY["keepDays"].jsNum * 86400000)))
  }

  public static func memoryFacts(_ db: Database, _ m: JSON, _ limits: JSON, _ t: Double, onsets known: [JSON]? = nil) throws -> JSON {
    let q = limits["queue"], windowMs = (q["readingMaxAgeSeconds"].jsNum + q["pollSeconds"].jsNum) * 1000
    let onsets = try (known ?? onsets(db, t)).map { $0["onset_mb"] }
    let since = try db.prepare("SELECT swapouts FROM memhist WHERE at >= ? AND at < ? AND swapouts IS NOT NULL ORDER BY at LIMIT 1").get(.number(t - windowMs), .number(t))
    let settleS = Limits.MEMORY_HISTORY["settleSeconds"].jsNum
    let low = try db.prepare("SELECT MIN(avail_mb) AS mb FROM memhist WHERE at >= ? AND at < ? AND avail_mb IS NOT NULL").get(.number(t - settleS * 1000), .number(t))?["mb"] ?? .null
    return Shadow.withFloor(m, onsets, since?["swapouts"] ?? .null, windowMs / 1000, low: low, settleS: settleS)
  }

  static func parsedData(_ row: JSON?) throws -> JSON {
    guard let row, let s = row["data"].asString, !s.isEmpty, s != "null" else { return .null }
    return try JSON.parse(s)
  }

  public static func latest(_ db: Database) throws -> JSON {
    try parsedData(try db.prepare("SELECT at, data FROM latest WHERE id = 1").get())
  }

  public static func latestRoom(_ db: Database) throws -> JSON {
    let parts = ["memory", "cpu", "disk", "battery"].map { "'\($0)', json_extract(data, '$.readings.\($0)')" }.joined(separator: ", ")
    return try parsedData(try db.prepare("SELECT json_object('at', json_extract(data, '$.at'), 'verdict', json_extract(data, '$.verdict'), 'readings', json_object(\(parts))) AS data FROM latest WHERE id = 1 AND data IS NOT NULL").get())
  }

  public static func reading(_ db: Database, _ limits: JSON, fresh: Bool = false, net: Bool = false, env: [String: String] = Env.current) throws -> JSON {
    let q = limits["queue"]
    let fits = { (d: JSON) -> Bool in !net || !d["readings"]["processes"].truthy || d["readings"]["processes"].has("byNet") }
    if !fresh {
      let hit: JSON = try db.tx {
        let now = nowMs()
        let row = try db.prepare("SELECT at, claimed, data FROM latest WHERE id = 1").get()
        let data = try parsedData(row)
        if data.truthy && fits(data) && now - (row?["at"].jsNum ?? .nan) < q["readingMaxAgeSeconds"].jsNum * 1000 { return data }
        if data.truthy && fits(data) && (row?["claimed"].truthy ?? false) && now - row!["claimed"].jsNum < 10000 { return data }
        try db.prepare("INSERT INTO latest (id, at, claimed, data) VALUES (1, 0, ?, NULL) ON CONFLICT (id) DO UPDATE SET claimed = excluded.claimed").run(.number(now))
        return .null
      }
      if hit.truthy { return hit }
    }
    var (readings, errors) = try takeReading(db.dir, net, env)
    let t = nowMs()
    if readings["memory"].truthy, let m = try? memoryFacts(db, readings["memory"], limits, t) { readings["memory"] = m }
    if let procs = readings["agentProcs"].asArray, let marked = try? Idle.idleRows(db, procs, t, limits) { readings["agentProcs"] = .array(marked) }
    let history = try db.prepare("SELECT at, free_gb AS freeGB FROM readings WHERE at >= ?").all(.number(t - 600000))
    var result: JSON = ["at": .string(isoString(t)), "readings": readings]
    for (k, v) in Verdict.judge(readings, limits, history: history, now: t).entries { result[k] = v }
    if !errors.keys.isEmpty { result["errors"] = errors }
    try db.tx {
      try db.prepare("INSERT INTO latest (id, at, claimed, data) VALUES (1, ?, NULL, ?) ON CONFLICT (id) DO UPDATE SET at = excluded.at, claimed = NULL, data = excluded.data")
        .run(.number(t), .string(result.stringify()))
      try keepReading(db, t, result, q)
    }
    _ = try? Notes.expire(db, t)
    try? Notes.writeFile(db, t)
    if let procs = readings["agentProcs"].asArray {
      let agentPids = Set(procs.filter { Procs.AGENTS[$0["name"].jsText] != nil }.map { $0["pid"].jsNum })
      _ = try? Sessions.pruneSessions(db.dir, { agentPids.contains($0) }, t)
      if let all = try? queue(db) {
        _ = try? Recent.recordPeaks(db, procs, t, nil, all["waiting"].array + all["running"].array + all["finishing"].array)
      }
      let live = Set(procs.map { $0["pid"].jsNum })
      _ = try? Subwork.refreshSubwork(db, live: { live.contains($0) }, now: t)
      tellIdle(db, procs, limits, t)
    }
    return result
  }

  static func keepReading(_ db: Database, _ t: Double, _ result: JSON, _ q: JSON) throws {
    let readings = result["readings"], last = try db.prepare("SELECT MAX(at) AS at FROM readings").get()?["at"] ?? .null
    if last.isNull || t - last.jsNum >= q["historyEverySeconds"].jsNum * 1000 {
      try db.prepare("INSERT OR REPLACE INTO readings (at, free_gb, memory_free, load_per_core, verdict, reasons) VALUES (?, ?, ?, ?, ?, ?)")
        .run(.number(t), readings["disk"]["freeGB"], readings["memory"]["freePercent"], readings["cpu"]["perCore"], result["verdict"],
             .string(result["reasons"].array.map(\.jsText).joined(separator: "; ")))
    }
    try db.prepare("DELETE FROM readings WHERE at < ?").run(.number(t - q["historyKeepHours"].jsNum * 3600000))
    try? saveMemory(db, t, readings["memory"])
    try? writeLast(db.dir, result)
  }

  static func tellIdle(_ db: Database, _ procs: [JSON], _ limits: JSON, _ t: Double) {
    let types = (try? Types.buildTypes(limits["types"])) ?? Types.defaultTypes
    let all = try? queue(db)
    let jobs = all.map { $0["waiting"].array + $0["running"].array + $0["finishing"].array } ?? []
    let live = Set(procs.map { $0["pid"].jsNum })
    _ = try? Idle.tellIdle(db, Idle.TellCtx(
      rows: procs, jobs: jobs, sessions: { Sessions.sessionFacts(db.dir, live: { live.contains($0) }, now: t) },
      estimates: { (try? loadEstimates(db, types, limits)) ?? .null }, types: types, limits: limits, at: t, dir: db.dir))
  }

  public static func alive(_ pid: JSON) -> Bool {
    guard pid.truthy, let p = pid.asDouble, p.isFinite, abs(p) < 2147483648 else { return false }
    if kill(pid_t(p), 0) == 0 { return true }
    return errno == EPERM
  }

  public static func owns(_ pid: JSON, _ start: JSON) -> Bool {
    guard let s = start.asDouble else { return alive(pid) }
    guard alive(pid), let p = pid.asDouble, let now = Native.startTime(pid_t(p)) else { return false }
    return abs(now - s) < 1
  }

  public static func supervised(_ j: JSON) -> Bool {
    if !j["pidStart"].isNull { return owns(j["pid"], j["pidStart"]) }
    return alive(j["pid"]) || (j["state"].asString == "running" && owns(j["childPid"], j["childStart"]))
  }

  public static func beatLimit(_ j: JSON) -> Double? {
    guard let every = j["beatEvery"].asDouble else { return nil }
    return BEAT_K * max(j["beatGap"].asDouble ?? 0, every + BUSY_MS)
  }

  public static func beatAge(_ j: JSON, _ now: Double) -> Double? {
    guard let limit = beatLimit(j), let hb = j["heartbeat"].asDouble, now - hb > limit else { return nil }
    return (now - hb) / 1000
  }

  @discardableResult
  public static func record(_ db: Database, _ job: JSON, _ o: JSON) throws -> Int {
    var more = JSONObject([("jobId", job["id"]), ("jobArrivedAt", job["arrived_at"]), ("cmdKey", job["cmd_key"])])
    let named: Set<String> = ["status", "endedAt", "durationS", "peakMB", "cpuS", "diskMB", "exitCode"]
    for (k, v) in o.entries where !named.contains(k) { more[k] = v }
    let endedAt = o.has("endedAt") ? o["endedAt"].jsNum : nowMs()
    let extra = FIELDS.filter { more.has($0.0) }
    func value(_ v: JSON) -> JSON {
      switch v {
      case .bool(let b): return .number(b ? 1 : 0)
      case .array, .object: return .string(v.stringify())
      default: return v
      }
    }
    let started = job["started_at"]
    let sql = "INSERT INTO ledger (type, label, project, session, cmd, forced, status, waited_s, duration_s, peak_mb, cpu_s, disk_mb, exit_code, started_at, ended_at\(extra.map { ", \($0.1)" }.joined()))"
      + "\n    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?\(String(repeating: ", ?", count: extra.count)))"
    var args: [JSON] = [
      job["type"], job["label"], job["project"], job["session"], job["cmd"], .number(job["forced"].truthy ? 1 : 0), o["status"],
      started.truthy ? .number((started.jsNum - job["arrived_at"].jsNum) / 1000) : .null, o["durationS"], o["peakMB"], o["cpuS"], o["diskMB"],
      o["exitCode"], started.truthy ? .string(isoString(started.jsNum)) : .null, .string(isoString(endedAt)),
    ]
    args += extra.map { value(more[$0.0] ?? .null) }
    return Int(try db.prepare(sql).run(args).lastInsertRowid)
  }

  public static func lost(_ j: JSON, _ now: Double) -> JSON {
    [
      "status": "lost", "endedAt": .number(now), "durationS": j["started_at"].truthy ? .number((now - j["started_at"].jsNum) / 1000) : .null,
      "peakMB": j["peak_mb"], "cpuS": j["cpu_s"], "pgid": j["child_pid"], "tmpPath": j["tmp_dir"], "tmpState": j["tmp_dir"].truthy ? "kept (run lost)" : .null,
    ]
  }

  @discardableResult
  static func recordLost(_ db: Database, _ j: JSON, _ o: JSON) throws -> Int {
    defer { Tell.job(db, j, "lost", "headroom: \(Tell.who(j)) was lost: its headroom run ended without recording it; its processes may still run (headroom board)") }
    return try record(db, j, o)
  }

  @discardableResult
  public static func sweep(_ db: Database, _ now: Double = nowMs(), old: Bool = false) throws -> [Int] {
    var gone: [Int] = []
    let all = try db.prepare("SELECT * FROM jobs").all()
    let ids = Set(all.map { jsNumber($0["id"].jsNum) })
    let owned = joinPath(db.dir, Tell.OWNED_DIR)
    for f in Sessions.listDir(owned) ?? [] where !ids.contains(String(f.split(separator: ".").last ?? "")) { unlink(joinPath(owned, f)) }
    for j in all {
      if old && j["heartbeat"] == 0 || supervised(asJob(j)) { continue }
      if ["running", "finishing"].contains(j["state"].asString) {
        try recordLost(db, j, lost(j, now))
      }
      Tell.disown(db.dir, j)
      try db.prepare("DELETE FROM jobs WHERE id = ?").run(j["id"])
      gone.append(j["id"].asInt ?? 0)
    }
    if !gone.isEmpty { wake(db.dir) }
    return gone
  }

  public static func asJob(_ j: JSON) -> JSON { asJob(j, orphan: j["pid_start"].isNull ? !alive(j["pid"]) : !owns(j["pid"], j["pid_start"])) }

  public static func asJob(_ j: JSON, orphan: Bool) -> JSON {
    var x: JSON = [
      "id": j["id"], "state": j["state"], "type": j["type"], "heavy": .bool(j["heavy"].truthy), "label": j["label"], "project": j["project"], "session": j["session"],
      "priority": j["priority"], "force": .bool(j["forced"].truthy), "pid": j["pid"], "arrivedAt": j["arrived_at"], "startedAt": j["started_at"], "heartbeat": j["heartbeat"],
      "orphan": .bool(orphan), "quietS": j["quiet_s"], "queueWaitedS": j["queue_wait_s"].or(0),
      "tmpDir": j["tmp_dir"], "childPid": j["child_pid"], "peakMB": j["peak_mb"], "footMB": j["foot_mb"], "pidStart": j["pid_start"], "childStart": j["child_start"],
      "beatEvery": j["beat_every"], "beatGap": j["beat_gap"],
    ]
    if let shape = Types.shape(j["cmd"].asString) { x["shape"] = .string(shape) }
    if j["cmd_key"].isString { x["key"] = j["cmd_key"] }
    return x
  }

  public static func queue(_ db: Database) throws -> JSON {
    let all = try db.prepare("SELECT * FROM jobs ORDER BY id").all().map(asJob)
    return [
      "waiting": .array(all.filter { $0["state"].asString == "waiting" }),
      "running": .array(all.filter { $0["state"].asString == "running" }),
      "finishing": .array(all.filter { $0["state"].asString == "finishing" }),
    ]
  }

  public static func history(_ db: Database, _ since: Double) throws -> [JSON] {
    try db.prepare("SELECT at, memory_free AS memoryFree, load_per_core AS loadPerCore, free_gb AS freeGB FROM readings WHERE at >= ? ORDER BY at").all(.number(since))
  }

  public static func runs(_ db: Database, _ limits: JSON) throws -> JSON {
    var by = JSON.emptyObject
    func ensure(_ type: String, _ project: String) {
      if !by.has(type) { by[type] = ["projects": .emptyObject] }
      if !by[type]["projects"].has(project) { by[type]["projects"][project] = ["ok": [], "n": 0, "failed": 0] }
    }
    let rows = try db.prepare("""
      SELECT id, cmd_key AS key, type, project, cmd, duration_s AS durationS, peak_mb AS peakMB, mem_basis AS memBasis, cpu_s AS cpuS, disk_peak_mb AS diskPeakMB, disk_peak_swap_mb AS diskPeakSwapMB,
          load_avg AS loadAvg FROM ledger WHERE status = 'done' AND exit_code = 0 AND COALESCE(instant_fail, 0) = 0 ORDER BY id DESC
      """).all()
    let keep = limits["queue"]["measuredLastRuns"].jsNum
    var shapes: [String: String?] = [:]
    func shapeOf(_ cmd: JSON) -> String? {
      guard let c = cmd.asString else { return nil }
      if let hit = shapes[c] { return hit }
      let s = Types.shape(c)
      shapes[c] = s
      return s
    }
    func add(_ s: inout JSON, _ r: JSON) {
      s["n"] = .number(s["n"].jsNum + 1)
      if Double(s["ok"].array.count) < keep { s["ok"].append(r) }
    }
    for row in rows {
      var r = row
      let project = r["project"], shape = shapeOf(r["cmd"])
      r.remove("project")
      r.remove("cmd")
      let type = r["type"].jsText, p = project.isNull ? "" : project.jsText
      ensure(type, p)
      let key = r["key"].asString, whole = r
      r.remove("id")
      r.remove("key")
      if let key {
        if !by[type].has("keys") { by[type]["keys"] = .emptyObject }
        var x = by[type]["keys"][key].isNull ? ["ok": [], "n": 0, "failed": 0] : by[type]["keys"][key]
        add(&x, whole)
        by[type]["keys"][key] = x
      }
      var s = by[type]["projects"][p]
      add(&s, r)
      if let shape {
        if !s.has("shapes") { s["shapes"] = .emptyObject }
        var x = s["shapes"][shape].isNull ? ["ok": [], "n": 0, "failed": 0] : s["shapes"][shape]
        add(&x, r)
        s["shapes"][shape] = x
      }
      by[type]["projects"][p] = s
    }
    for r in try db.prepare("SELECT type, project, cmd FROM ledger WHERE status = 'done' AND exit_code != 0 AND COALESCE(instant_fail, 0) = 0").all() {
      let type = r["type"].jsText, p = r["project"].isNull ? "" : r["project"].jsText
      ensure(type, p)
      by[type]["projects"][p]["failed"] = .number(by[type]["projects"][p]["failed"].jsNum + 1)
      if let shape = shapeOf(r["cmd"]), by[type]["projects"][p]["shapes"].has(shape) {
        by[type]["projects"][p]["shapes"][shape]["failed"] = .number(by[type]["projects"][p]["shapes"][shape]["failed"].jsNum + 1)
      }
    }
    return by
  }

  public static func commandId(_ db: Database, _ key: String?) -> Int? {
    guard let key, let row = try? db.prepare("SELECT id FROM commands WHERE key = ?").get(.string(key)) else { return nil }
    return Int(row["id"].jsNum)
  }

  public static func withCommand(_ e: JSON, _ id: Int?) -> JSON {
    guard let id, e.truthy else { return e }
    var out = e
    out["basis"] = .string("\(e["basis"].jsText) [command \(id)]")
    return out
  }

  public static func loadEstimates(_ db: Database, _ types: TypeSet, _ limits: JSON) throws -> JSON {
    Estimate.estimates(types, try runs(db, limits), calm: limits["queue"]["calmLoadPerCore"].asDouble)
  }

  public static func estimates(_ db: Database, _ types: TypeSet, _ limits: JSON, for jobs: [JSON], counted: Bool = true) throws -> JSON {
    let q = limits["queue"], keep = JSON.number(min(1e9, max(0, q["measuredLastRuns"].jsNum)).rounded(.up))
    func runs(_ type: String, _ match: String, _ value: String) throws -> [JSON] {
      try db.prepare("""
        SELECT id, duration_s AS durationS, peak_mb AS peakMB, mem_basis AS memBasis, cpu_s AS cpuS, disk_peak_mb AS diskPeakMB, disk_peak_swap_mb AS diskPeakSwapMB, load_avg AS loadAvg
            FROM ledger WHERE type = ? AND \(match) = ? AND status = 'done' AND exit_code = 0 AND COALESCE(instant_fail, 0) = 0 ORDER BY id DESC LIMIT ?
        """).all(.string(type), .string(value), keep)
    }
    var keys: [String: JSON] = [:], projects: [String: JSON] = [:], counting: Set<String> = []
    for j in jobs {
      let type = j["type"].jsText, p = j["project"].isNull ? "" : j["project"].jsText, key = j["key"].asString
      if let key, keys[type]?[key].isNull ?? true {
        let same = try runs(type, "cmd_key", key)
        if !same.isEmpty { keys[type, default: .emptyObject][key] = ["ok": .array(same), "n": JSON(same.count), "failed": 0] }
      }
      if let key, keys[type]?[key].isNull == false { continue }
      if projects[type]?[p].isNull ?? true {
        let own = try runs(type, "COALESCE(project, '')", p)
        projects[type, default: .emptyObject][p] = ["ok": .array(own), "n": JSON(own.count), "failed": 0]
      }
      if counted || key == nil { counting.insert(type) }
    }
    for type in counting {
      let rows = try db.prepare("""
        SELECT COALESCE(project, '') AS project, SUM(exit_code = 0) AS n, SUM(exit_code != 0) AS failed
            FROM ledger WHERE type = ? AND status = 'done' AND COALESCE(instant_fail, 0) = 0 GROUP BY 1
        """).all(.string(type))
      for r in rows {
        let p = r["project"].jsText
        projects[type]![p] = ["ok": projects[type]![p]["ok"], "n": r["n"].or(0), "failed": projects[type]![p].isNull ? 0 : r["failed"].or(0)]
      }
    }
    let asked = Set(jobs.map { $0["type"].jsText })
    let by = JSON(asked.map { ($0, ["projects": projects[$0] ?? .emptyObject, "keys": keys[$0] ?? .emptyObject]) })
    return Estimate.estimates(TypeSet(list: types.list.filter { asked.contains($0.name) }, other: types.other), by, calm: q["calmLoadPerCore"].asDouble)
  }

  public static func instantFails(_ db: Database, _ project: JSON, _ since: Double) throws -> [JSON] {
    try db.prepare("""
      SELECT id, session, type, ended_at AS endedAt FROM ledger
          WHERE id > COALESCE((SELECT id FROM ledger WHERE ended_at < ? ORDER BY id DESC LIMIT 1), 0) AND instant_fail = 1 AND project IS ? AND ended_at >= ? ORDER BY id
      """).all(.string(isoString(since - 86400000)), project, .string(isoString(since)))
  }

  public static func today(_ db: Database, _ now: Double = nowMs()) throws -> JSON {
    let day = startOfLocalDay(now)
    let r = try db.prepare("""
      SELECT COUNT(*) AS runs, COALESCE(SUM(waited_s), 0) AS waitedS, COALESCE(SUM(waited_s >= 1), 0) AS queued,
          COALESCE(SUM(status = 'done' AND exit_code != 0 AND COALESCE(instant_fail, 0) = 0), 0) AS failed, COALESCE(SUM(instant_fail = 1), 0) AS failedFast,
          COALESCE(SUM(status = 'lost'), 0) AS lost, COALESCE(SUM(CASE WHEN tmp_state LIKE 'kept%' THEN tmp_left_mb ELSE 0 END), 0) AS tmpKeptMB
          FROM ledger WHERE ended_at >= ?
      """).get(.string(isoString(day))) ?? .emptyObject
    var out: JSON = ["since": .string(isoString(day))]
    for (k, v) in r.entries { out[k] = v }
    out["waitedS"] = .number(jsRound(r["waitedS"].jsNum))
    out["tmpKeptMB"] = .number(jsRound(r["tmpKeptMB"].jsNum * 10) / 10)
    return out
  }

  public static let ROW = """
id, type, label, project, session, cmd, forced, status, exit_code AS exitCode, signal, waited_s AS waitedS, duration_s AS durationS,
  peak_mb AS peakMB, cpu_s AS cpuS, cores_used AS coresUsed, load_start AS loadStart, load_avg AS loadAvg, disk_peak_mb AS diskPeakMB,
  disk_peak_swap_mb AS diskPeakSwapMB, swap_grew_mb AS swapGrewMB, tmp_left_mb AS tmpLeftMB, tmp_files AS tmpFiles, tmp_at_least AS tmpAtLeast,
  tmp_state AS tmpState, tmp_path AS tmpPath, cwd_grew_mb AS cwdGrewMB, watch_grew AS watchGrew, quiet_max_s AS quietMaxS, pgid,
  est_minutes AS estMinutes, est_mem_mb AS estMemMB, est_basis AS estBasis, measure_ms AS measureMs,
  left_alive AS leftAlive, left_procs AS leftProcs, overdue, stopped_by AS stoppedBy, instant_fail AS instantFail, started_at AS startedAt, ended_at AS endedAt
"""

  public static func rows(_ db: Database, _ whereSQL: String = "", _ args: [JSON] = [], _ limit: Int = -1) throws -> [JSON] {
    func parse(_ v: JSON) throws -> JSON { v.truthy ? try JSON.parse(v.jsText) : .null }
    return try db.prepare("SELECT \(ROW) FROM ledger \(whereSQL) ORDER BY id DESC LIMIT ?").all(args + [.number(Double(limit))]).map { r in
      var x = r
      x["forced"] = .bool(r["forced"].truthy)
      x["tmpAtLeast"] = r["tmpAtLeast"].isNull ? .null : .bool(r["tmpAtLeast"].truthy)
      x["watchGrew"] = try parse(r["watchGrew"])
      x["leftProcs"] = try parse(r["leftProcs"])
      x["overdue"] = r["overdue"].isNull ? .null : .bool(r["overdue"].truthy)
      x["measureMs"] = try parse(r["measureMs"])
      x["instantFail"] = .bool(r["instantFail"].truthy)
      return x
    }
  }
}
