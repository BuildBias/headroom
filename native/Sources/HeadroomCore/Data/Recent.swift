import Foundation

public enum Recent {
  static let DAY: Double = 86400000
  static let HEADROOM_SLACK_MS: Double = 5000

  static func round1(_ v: Double) -> Double { jsRound(v * 10) / 10 }

  static func jsMax(_ a: Double, _ b: Double) -> Double { a.isNaN || b.isNaN ? .nan : max(a, b) }

  static let NAMES = "CREATE TABLE IF NOT EXISTS cmdnames (id TEXT PRIMARY KEY, name TEXT NOT NULL, seen_at INTEGER NOT NULL)"

  public struct Lookup {
    public var peaks: [String: JSON]
    public var runs: [JSON]
    public var names: [String: String]
    public init(peaks: [String: JSON] = [:], runs: [JSON] = [], names: [String: String] = [:]) {
      self.peaks = peaks
      self.runs = runs
      self.names = names
    }
  }

  @discardableResult
  public static func recordPeaks(_ db: Database, _ rows: [JSON], _ at: Double, _ sessions: JSON? = nil, _ jobs: [JSON] = []) throws -> Int {
    let live = Set(rows.map { $0["pid"].jsNum })
    let list = sessions?.asArray ?? Sessions.sessionFacts(db.dir, live: { live.contains($0) }, now: at)
    var seen: [JSON] = []
    _ = Procs.agents(rows, jobs, at: at, sessions: list, recent: { f, running in
      for c in running.array where c["id"].truthy && c["count"].truthy {
        var x = c
        x["sid"] = c["sid"].or(f["sid"])
        seen.append(x)
      }
      return .null
    })
    try db.tx {
      let up = try db.prepare("""
        INSERT INTO cmdpeaks (id, session, peak_mb, peak_cpu, seen_at, headroom) VALUES (?, ?, ?, ?, ?, ?)
              ON CONFLICT (id) DO UPDATE SET peak_mb = MAX(peak_mb, excluded.peak_mb), peak_cpu = MAX(peak_cpu, excluded.peak_cpu), seen_at = excluded.seen_at, headroom = MAX(COALESCE(headroom, 0), excluded.headroom)
        """)
      for c in seen {
        try up.run(c["id"], c["sid"], .number(round1(c["mb"].jsNum)), .number(round1(c["cpu"].jsNum)), .number(at), .number(c["headroom"].truthy ? 1 : 0))
      }
      try db.prepare("DELETE FROM cmdpeaks WHERE seen_at < ?").run(.number(at - DAY))
      try db.exec(NAMES)
      let named = try db.prepare("INSERT INTO cmdnames (id, name, seen_at) VALUES (?, ?, ?) ON CONFLICT (id) DO UPDATE SET seen_at = excluded.seen_at")
      for c in seen where c["name"].truthy { try named.run(c["id"], c["name"], .number(at)) }
      try db.prepare("DELETE FROM cmdnames WHERE seen_at < ?").run(.number(at - DAY))
    }
    return seen.count
  }

  public static func recentLookup(_ db: Database, _ now: Double = nowMs()) throws -> Lookup {
    let since = now - Limits.RECENT["hours"].jsNum * 3600000 - DAY
    var peaks: [JSON] = []
    if let p = try? db.prepare("SELECT id, peak_mb AS mb, peak_cpu AS cpu, seen_at AS seenAt FROM cmdpeaks WHERE seen_at >= ?").all(.number(since)) { peaks = p }
    let runs = try db.prepare("""
      SELECT id, type, label, cmd, session, duration_s AS durationS, peak_mb AS peakMB, started_at AS startedAt, ended_at AS endedAt
          FROM ledger WHERE ended_at >= ? AND session IS NOT NULL
      """).all(.string(isoString(since))).map { r -> JSON in
      var x = r
      x["start"] = r["startedAt"].truthy ? JSON(parseISO(r["startedAt"].jsText) ?? .nan) : .null
      x["end"] = .number(parseISO(r["endedAt"].jsText) ?? .nan)
      return x
    }
    var map: [String: JSON] = [:]
    for p in peaks { map[p["id"].jsText] = p }
    var names: [String: String] = [:]
    if let rows = try? db.prepare("SELECT id, name FROM cmdnames WHERE seen_at >= ?").all(.number(since)) {
      for r in rows { names[r["id"].jsText] = r["name"].jsText }
    }
    return Lookup(peaks: map, runs: runs, names: names)
  }

  static func headroomRun(_ runs: [JSON], _ sid: JSON, _ startedAt: Double, _ endedAt: Double) -> JSON? {
    let fits = runs.filter { r in
      r["session"] == sid && r["end"].jsNum >= startedAt && r["end"].jsNum <= endedAt + HEADROOM_SLACK_MS
        && (r["start"].isNull || r["start"].jsNum >= startedAt - HEADROOM_SLACK_MS)
    }
    return jsSort(fits) { a, b in b["end"].jsNum - a["end"].jsNum }.first
  }

  public static func recentOf(_ f: JSON, _ running: JSON, _ look: Lookup, _ now: Double = nowMs()) -> JSON {
    if !f.truthy { return ["main": [], "subs": .emptyObject] }
    let hours = Limits.RECENT["hours"].jsNum
    let live = Set(running.array.map { $0["id"] }.filter(\.truthy).map(\.jsText))
    var items: [(agentId: JSON, item: JSON)] = []
    var done = Set<String>()
    for r in f["records"].array {
      guard r["u"].truthy else { continue }
      let u = r["u"].jsText
      if live.contains(u) || done.contains(u) { continue }
      let startedAt = r["t"].jsNum * 1000
      let p = look.peaks[u]
      var endedAt: Double, tookS: Double, failed = false
      if r["bg"].truthy {
        guard let p else { continue }
        endedAt = p["seenAt"].jsNum
        tookS = (endedAt - startedAt) / 1000
      } else {
        let e = f["ends"][u]
        if e.isNull { continue }
        endedAt = e["t"].jsNum * 1000
        failed = e["event"].asString == "PostToolUseFailure"
        tookS = e["durationMs"].isNull ? (endedAt - startedAt) / 1000 : e["durationMs"].jsNum / 1000
      }
      if now - endedAt > hours * 3600000 { continue }
      done.insert(u)
      let run = headroomRun(look.runs, f["sid"], startedAt, endedAt)
      let took = run.map { $0["durationS"].isNull ? tookS : $0["durationS"].jsNum } ?? tookS
      let item: JSON = [
        "id": r["u"], "name": r["name"].truthy ? r["name"] : JSON(look.names[u] ?? run.flatMap { $0["label"].truthy ? $0["label"].jsText : Types.shape($0["cmd"].asString) }), "startedAt": .number(startedAt), "endedAt": .number(endedAt), "tookS": .number(round1(jsMax(0, took))), "failed": .bool(failed),
        "peakMB": (run?["peakMB"]).flatMap { $0.isNull ? JSON?.none : $0 } ?? p?["mb"] ?? .null, "peakCpu": p?["cpu"] ?? .null,
        "headroom": run.map { ["jobId": $0["id"], "type": $0["type"]] } ?? .null,
      ]
      items.append((r["agentId"], item))
    }
    items = jsSort(items) { a, b in
      let d = b.item["endedAt"].jsNum - a.item["endedAt"].jsNum
      return d != 0 && !d.isNaN ? d : b.item["startedAt"].jsNum - a.item["startedAt"].jsNum
    }
    var main: [JSON] = [], subs = JSONObject()
    for (agentId, item) in items {
      if !agentId.truthy {
        if Double(main.count) < Limits.RECENT["main"].jsNum { main.append(item) }
        continue
      }
      var list = subs[agentId.jsText]?.array ?? []
      if Double(list.count) < Limits.RECENT["sub"].jsNum { list.append(item) }
      subs[agentId.jsText] = .array(list)
    }
    return ["main": .array(main), "subs": .object(subs)]
  }

  public static func recentFn(_ db: Database, _ now: Double = nowMs()) throws -> (JSON, JSON) -> JSON {
    let look = try recentLookup(db, now)
    return { f, running in recentOf(f, running, look, now) }
  }
}
