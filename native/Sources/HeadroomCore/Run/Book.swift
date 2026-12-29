import Foundation

public enum Book {
  static let FOREIGN = "heartbeat != 0 OR (state = 'running' AND beat_gap IS NULL)"

  static func basis(_ rows: [JSON]) -> String { rows.map { "\($0["id"]):\($0["state"])" }.joined(separator: " ") }

  public static func begin(_ db: Database, _ now: Double = nowMs()) throws -> (missing: [JSON], next: Double) {
    try db.tx {
      try Store.sweep(db, now)
      let top = try db.prepare("SELECT MAX(COALESCE((SELECT MAX(id) FROM jobs), 0), COALESCE((SELECT MAX(job_id) FROM ledger), 0)) AS top").get()!["top"].jsNum
      return (try db.prepare("SELECT * FROM jobs WHERE heartbeat = 0 ORDER BY id").all(), top + 1)
    }
  }

  public static func apply(_ db: Database, _ changes: [Change], _ now: Double = nowMs(), limits: JSON = Limits.defaults) throws -> Saved {
    var out = Saved(), queue = false
    if changes.isEmpty { return out }
    try db.tx {
      let seen = basis(try db.prepare("SELECT id, state FROM jobs WHERE \(FOREIGN) ORDER BY id").all())
      for c in changes {
        switch c {
        case .put(let conn, let row, let basis):
          queue = true
          let there = try db.prepare("SELECT arrived_at, heartbeat FROM jobs WHERE id = ?").get(row["id"])
          if let there, there["heartbeat"] != 0 || there["arrived_at"] != row["arrived_at"] { out.taken.insert(conn) }
          if out.taken.contains(conn) || basis.map({ $0 != seen }) ?? false {
            out.refused.insert(conn)
            continue
          }
          try put(db, row)
          if basis != nil, let n = Store.commandId(db, row["cmd_key"].asString) {
            out.more[conn] = ["command": JSON(n)]
            if let known = try Servers.isKnown(db, row["type"].jsText, row["cmd_key"].asString, limits) { out.more[conn]!["server"] = .bool(known) }
          }
        case .drop(let row):
          queue = true
          try remove(db, row)
        case .end(let conn, let row, let stats):
          queue = true
          let id = try end(db, row, stats)
          if let conn { out.more[conn] = ["run": JSON(id)] }
          if let conn, stats["instantFail"].truthy {
            out.more[conn]?["instant"] = .array(try Store.instantFails(db, row["project"], now - stats["instantMinutes"].jsNum * 60000))
          }
        case .command(let c):
          try db.prepare("INSERT OR IGNORE INTO commands (key, dir, command) VALUES (?, ?, ?)").run(c["key"], c["dir"], c["command"])
        case .hint(let h): try Hints.saveHint(db, session: h["session"], key: h["key"], description: h["description"], now: now)
        case .note(let conn, let n):
          out.more[conn] = try Notes.post(db, text: n["text"].jsText, hours: n["hours"].jsNum, project: n["project"], session: n["session"], now: now)
          try Notes.writeFile(db, now)
        case .unnote(let conn, let id):
          out.more[conn] = ["found": .bool(try Notes.remove(db, id) > 0)]
          try Notes.writeFile(db, now)
        case .shadow(let list): try Shadow.saveShadow(db, list, now)
        case .reading(let r, let q): try Store.keepReading(db, now, r, q)
        case .sweep: try Store.sweep(db, now, old: true)
        case .sample(let every): Store.sampleMemory(db, now, every: every)
        case .learned(let l): try db.part { try l.save(db) }
        }
      }
      try Notes.touch(db, now)
      if !out.refused.isEmpty { out.top = try db.prepare("SELECT MAX(id) AS top FROM jobs").get()!["top"].or(0).jsNum }
    }
    if queue { Store.wake(db.dir) }
    return out
  }

  static func queue(_ db: Database, _ mine: [JSON]?) throws -> JSON {
    let rows = try db.prepare("SELECT * FROM jobs\(mine == nil ? "" : " WHERE heartbeat != 0") ORDER BY id").all().map(Store.asJob), living = rows.filter(Store.supervised)
    var out = Keeper.queue(jsSort((mine ?? []) + living) { $0["id"].jsNum - $1["id"].jsNum })
    out["dead"] = .bool(living.count < rows.count)
    return out
  }

  static let COLUMNS = ["state", "type", "heavy", "label", "project", "session", "agent", "bg", "cmd", "priority", "forced", "pid", "pid_start", "arrived_at", "started_at", "heartbeat", "cmd_key",
                        "child_pid", "child_start", "free_before", "peak_mb", "cpu_s", "quiet_s", "foot_mb", "queue_wait_s", "tmp_dir", "beat_gap", "ports"]

  static let KEPT = ["state": "CASE excluded.state WHEN 'waiting' THEN state ELSE excluded.state END", "started_at": "COALESCE(excluded.started_at, started_at)"]

  static func put(_ db: Database, _ row: JSON) throws {
    try db.prepare("""
      INSERT INTO jobs (id, \(COLUMNS.joined(separator: ", "))) VALUES (?\(String(repeating: ", ?", count: COLUMNS.count)))
          ON CONFLICT (id) DO UPDATE SET \(COLUMNS.map { "\($0) = \(KEPT[$0] ?? "excluded.\($0)")" }.joined(separator: ", "))
      """).run([row["id"]] + COLUMNS.map { row[$0] })
    if row["ports"].truthy { try db.prepare("UPDATE commands SET server = 1 WHERE key = ? AND server IS NULL").run(row["cmd_key"]) }
  }

  @discardableResult
  static func remove(_ db: Database, _ row: JSON) throws -> Bool {
    Tell.disown(db.dir, row)
    return try db.prepare("DELETE FROM jobs WHERE id = ? AND arrived_at = ?").run(row["id"], row["arrived_at"]).changes > 0
  }

  static func end(_ db: Database, _ row: JSON, _ stats: JSON) throws -> Int {
    if try !remove(db, row), let known = try db.prepare("SELECT id, status FROM ledger WHERE job_id = ? AND job_arrived_at = ?").get(row["id"], row["arrived_at"]) {
      if known["status"].asString != "lost" || stats["status"].asString == "lost" { return Int(known["id"].jsNum) }
      try db.prepare("DELETE FROM ledger WHERE id = ?").run(known["id"])
    }
    if stats["status"].asString != "lost" { return try Store.record(db, row, stats) }
    return try Store.recordLost(db, row, stats)
  }
}

extension Book {
  static let LOG_PAGES = 1000.0

  static func checkpoint(_ db: Database, idle: Bool) {
    func size(_ f: String) -> Double { var s = stat(); return stat(f, &s) == 0 ? Double(s.st_size) : 0 }
    let file = joinPath(db.dir, "headroom.db"), page = (try? db.prepare("PRAGMA page_size").get()?["page_size"].jsNum) ?? 4096
    if size(file + "-wal") < (idle ? LOG_PAGES * page : max(LOG_PAGES * page, size(file))) { return }
    try? db.exec("PRAGMA wal_checkpoint(PASSIVE)")
    if let v = try? db.prepare("PRAGMA user_version").get()?["user_version"] { try? db.exec("PRAGMA user_version = \(v)") }
  }
}

public final class Settings {
  let env: [String: String]
  public private(set) var limits = Limits.defaults, types = Types.defaultTypes, stamp = ""

  public init(_ env: [String: String]) {
    self.env = env
    refresh()
  }

  func refresh() {
    let file = Paths.configFile(env)
    var st = stat()
    let now = stat(file, &st) == 0 ? "\(file) \(st.st_size) \(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec)" : "none"
    if now == stamp { return }
    stamp = now
    limits = Limits.loadLimits(file)
    if let s = Env.get("HEADROOM_POLL_SECONDS", env).map({ JSON.string($0).jsNum }), s > 0 { limits["queue"]["pollSeconds"] = .number(s) }
    types = (try? Types.buildTypes(limits["types"])) ?? Types.defaultTypes
  }
}

struct Onsets {
  var list: [(at: Double, mb: Double)] = [], seen = 0.0

  mutating func read(_ db: Database, _ now: Double) throws -> [JSON] {
    let keep = now - Limits.MEMORY_HISTORY["keepDays"].jsNum * 86400000, from = seen
    list = (list.filter { $0.at >= keep && $0.at < from } + (try Store.onsets(db, now, after: from)).map { ($0["at"].jsNum, $0["onset_mb"].jsNum) }).sorted { $0.mb < $1.mb }
    seen = now - Limits.MEMORY_HISTORY["gapSeconds"].jsNum * 1000
    return list.map { .number($0.mb) }
  }
}

public final class Sight {
  public let db: Database
  let env: [String: String], settings: Settings
  var taken: (at: Double, result: JSON) = (0, .null), kept = 0.0, onsets = Onsets()
  var limits: JSON { settings.limits }
  var types: TypeSet { settings.types }

  public init(_ db: Database, env: [String: String] = Env.current) {
    self.db = db
    self.env = env
    settings = Settings(env)
  }

  func reading(_ now: Double, maxAge: Double) throws -> JSON {
    if now - taken.at < maxAge { return taken.result }
    var readings: JSON
    if let fake = try Store.fakeReading(env) { readings = fake.readings } else {
      readings = ["memory": Native.memory(), "cpu": Native.cpu(), "disk": Read.readDisk() ?? .null, "battery": Native.battery() ?? .null, "thermal": Native.thermal()]
    }
    if readings["memory"].truthy, let m = try? Store.memoryFacts(db, readings["memory"], limits, now, onsets: onsets.read(db, now)) { readings["memory"] = m }
    let history = try db.prepare("SELECT at, free_gb AS freeGB FROM readings WHERE at >= ?").all(.number(now - 600000))
    var result: JSON = ["at": .string(isoString(now)), "readings": readings]
    for (k, v) in Verdict.judge(readings, limits, history: history, now: now).entries { result[k] = v }
    taken = (now, result)
    return result
  }

  func take(_ at: Double, _ result: JSON) { if at > taken.at { taken = (at, result) } }

  public func look(_ jobs: [JSON], seats: Set<Int> = [], fresh: Bool, _ now: Double = nowMs()) throws -> (look: Look, changes: [Change]) {
    settings.refresh()
    var look = Look(), changes: [Change] = []
    look.seats = seats
    look.limits = limits
    let rows = try db.prepare("SELECT * FROM jobs WHERE \(Book.FOREIGN) ORDER BY id").all()
    look.basis = Book.basis(rows)
    look.flipped = Set(rows.filter { $0["heartbeat"] == 0 }.map { $0["id"].jsNum })
    let old = rows.filter { $0["heartbeat"] != 0 }
    look.old = old.filter { Store.supervised(Store.asJob($0)) }
    if look.old.count < old.count { changes.append(.sweep) }
    look.top = rows.last?["id"].jsNum ?? 0
    look.estimates = try Store.estimates(db, types, limits, for: jobs + look.old.map { Store.asJob($0, orphan: false) }, counted: false)
    look.reading = try reading(now, maxAge: fresh ? 0 : limits["queue"]["readingMaxAgeSeconds"].jsNum * 1000)
    if now - kept >= limits["queue"]["historyEverySeconds"].jsNum * 1000 {
      kept = now
      changes.append(.reading(look.reading, limits["queue"]))
    }
    return (look, changes)
  }

  public func greet(_ row: JSON, _ ask: JSON, _ now: Double = nowMs()) -> (row: JSON, notes: [String]) {
    var row = row
    if row["label"].isNull, let name = try? Hints.findHint(db, ask["hint"], session: row["session"], mine: ask["mine"], now: now), name.truthy { row["label"] = name }
    let notes = ask["quiet"].truthy ? [] : (try? Notes.active(db, project: row["project"], notSession: row["session"], now: now)) ?? []
    return (row, Notes.noteLines(notes, 3, now))
  }

  public func facts(_ ask: JSON, _ mine: [JSON]?, _ now: Double = nowMs()) throws -> JSON {
    settings.refresh()
    var out = try Book.queue(db, mine)
    out["now"] = .number(now)
    if ask["notes"].truthy { out["notes"] = .array(try Notes.active(db, project: ask["project"], everything: ask["everything"].truthy, notSession: ask["session"], now: now)) }
    let me = ask["me"], others = out["waiting"].array + out["running"].array
    if !me.truthy { return out }
    let quiet = ask["quiet"].truthy || !ask["counted"].truthy && !me["heavy"].truthy && others.isEmpty
    out["quiet"] = .bool(quiet)
    out["estimates"] = try Store.estimates(db, types, limits, for: [me] + (quiet ? [] : others), counted: ask["counted"].truthy)
    out["command"] = JSON(Store.commandId(db, me["key"].asString))
    if quiet { return out }
    out["instant"] = JSON(try Store.instantFails(db, me["project"], now - limits["queue"]["instantFailWindowMinutes"].jsNum * 60000).count)
    if ask["counted"].truthy { return out }
    let known = try Store.latestRoom(db)
    let at = known.truthy ? parseISO(known["at"].jsText) ?? .nan : .nan
    out["reading"] = now - at < 120000 && at > taken.at ? known : try reading(now, maxAge: 120000)
    return out
  }
}
