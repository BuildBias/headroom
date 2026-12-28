import Foundation

public enum Recent {
  static let DAY: Double = 86400000
  static let HEADROOM_SLACK_MS: Double = 5000

  static func round1(_ v: Double) -> Double { jsRound(v * 10) / 10 }

  static func jsMax(_ a: Double, _ b: Double) -> Double { a.isNaN || b.isNaN ? .nan : max(a, b) }

  static let NAMES = "CREATE TABLE IF NOT EXISTS cmdnames (id TEXT PRIMARY KEY, name TEXT NOT NULL, seen_at INTEGER NOT NULL)"

  public struct Lookup {
    public var peaks: [String: JSON]
    public var runs: [JSON] { didSet { index() } }
    public var names: [String: String]
    var runsOf: [String: [JSON]] = [:]

    public init(peaks: [String: JSON] = [:], runs: [JSON] = [], names: [String: String] = [:]) {
      self.peaks = peaks
      self.runs = runs
      self.names = names
      index()
    }

    mutating func index() { runsOf = Dictionary(grouping: runs) { $0["session"].jsText } }
  }

  public final class Memory {
    public private(set) var look = Lookup()
    var isLoaded = false, stamp: JSON = .null, unsaved: [String: JSON] = [:], live: Set<String> = [], savedAt = 0.0
    public init() {}

    func refresh(_ db: Database, _ now: Double, stamp: JSON) throws {
      if !isLoaded { (look.peaks, look.names, isLoaded) = (try Recent.peaks(db, now), Recent.names(db, now), true) }
      if self.stamp != stamp { (look.runs, self.stamp) = (try Recent.runs(db, now), stamp) }
    }

    func saw(_ list: [JSON], _ at: Double) {
      for c in list {
        let id = c["id"].jsText, was = look.peaks[id] ?? .null
        let mb = round1(c["mb"].jsNum), cpu = round1(c["cpu"].jsNum)
        look.peaks[id] = ["id": c["id"], "mb": .number(max(was["mb"].or(.number(mb)).jsNum, mb)), "cpu": .number(max(was["cpu"].or(.number(cpu)).jsNum, cpu)), "seenAt": .number(at)]
        if c["name"].truthy { look.names[id] = c["name"].jsText }
        var x = c
        x["seenAt"] = .number(at)
        for k in ["mb", "cpu"] { x[k] = look.peaks[id]![k] }
        unsaved[id] = x
      }
    }

    func due(_ now: Double, every ms: Double) -> [JSON]? {
      let ids = Set(unsaved.filter { $0.value["seenAt"].jsNum == now }.keys)
      defer { live = ids }
      if unsaved.isEmpty || now - savedAt < ms && live.isSubset(of: ids) { return nil }
      defer { unsaved = [:] }
      savedAt = now
      look.peaks = look.peaks.filter { $0.value["seenAt"].jsNum >= now - DAY }
      look.names = look.names.filter { look.peaks[$0.key] != nil }
      return Array(unsaved.values)
    }
  }

  static func running(_ f: JSON, _ running: JSON) -> [JSON] {
    running.array.filter { $0["id"].truthy && $0["count"].truthy }.map { c in
      var x = c
      x["sid"] = c["sid"].or(f["sid"])
      return x
    }
  }

  static func save(_ db: Database, _ seen: [JSON], _ at: Double) throws {
    try db.tx {
      let up = try db.prepare("""
        INSERT INTO cmdpeaks (id, session, peak_mb, peak_cpu, seen_at, headroom) VALUES (?, ?, ?, ?, ?, ?)
              ON CONFLICT (id) DO UPDATE SET peak_mb = MAX(peak_mb, excluded.peak_mb), peak_cpu = MAX(peak_cpu, excluded.peak_cpu), seen_at = excluded.seen_at, headroom = MAX(COALESCE(headroom, 0), excluded.headroom)
        """)
      for c in seen {
        try up.run(c["id"], c["sid"], .number(round1(c["mb"].jsNum)), .number(round1(c["cpu"].jsNum)), c["seenAt"].or(.number(at)), .number(c["headroom"].truthy ? 1 : 0))
      }
      try db.prepare("DELETE FROM cmdpeaks WHERE seen_at < ?").run(.number(at - DAY))
      try db.exec(NAMES)
      let named = try db.prepare("INSERT INTO cmdnames (id, name, seen_at) VALUES (?, ?, ?) ON CONFLICT (id) DO UPDATE SET seen_at = excluded.seen_at")
      for c in seen where c["name"].truthy { try named.run(c["id"], c["name"], c["seenAt"].or(.number(at))) }
      try db.prepare("DELETE FROM cmdnames WHERE seen_at < ?").run(.number(at - DAY))
    }
  }

  static func since(_ now: Double) -> Double { now - Limits.RECENT["hours"].jsNum * 3600000 - DAY }

  static func peaks(_ db: Database, _ now: Double) throws -> [String: JSON] {
    let rows = (try? db.prepare("SELECT id, peak_mb AS mb, peak_cpu AS cpu, seen_at AS seenAt FROM cmdpeaks WHERE seen_at >= ?").all(.number(since(now)))) ?? []
    return Dictionary(rows.map { ($0["id"].jsText, $0) }) { $1 }
  }

  static func names(_ db: Database, _ now: Double) -> [String: String] {
    let rows = (try? db.prepare("SELECT id, name FROM cmdnames WHERE seen_at >= ?").all(.number(since(now)))) ?? []
    return Dictionary(rows.map { ($0["id"].jsText, $0["name"].jsText) }) { $1 }
  }

  static func runs(_ db: Database, _ now: Double) throws -> [JSON] {
    try db.prepare("""
      SELECT id, type, label, cmd, session, duration_s AS durationS, peak_mb AS peakMB, started_at AS startedAt, ended_at AS endedAt
          FROM ledger WHERE ended_at >= ? AND session IS NOT NULL
      """).all(.string(isoString(since(now)))).map { r -> JSON in
      var x = r
      x["start"] = r["startedAt"].truthy ? JSON(parseISO(r["startedAt"].jsText) ?? .nan) : .null
      x["end"] = .number(parseISO(r["endedAt"].jsText) ?? .nan)
      return x
    }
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
    var items: [(record: JSON, startedAt: Double, endedAt: Double, tookS: Double, failed: Bool)] = []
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
      items.append((r, startedAt, endedAt, tookS, failed))
    }
    items = jsSort(items) { a, b in
      let d = b.endedAt - a.endedAt
      return d != 0 && !d.isNaN ? d : b.startedAt - a.startedAt
    }
    func item(_ x: (record: JSON, startedAt: Double, endedAt: Double, tookS: Double, failed: Bool)) -> JSON {
      let r = x.record, u = r["u"].jsText, p = look.peaks[u], run = headroomRun(look.runsOf[f["sid"].jsText] ?? [], f["sid"], x.startedAt, x.endedAt)
      let took = run.map { $0["durationS"].isNull ? x.tookS : $0["durationS"].jsNum } ?? x.tookS
      return [
        "id": r["u"], "name": r["name"].truthy ? r["name"] : JSON(look.names[u] ?? run.flatMap { $0["label"].truthy ? $0["label"].jsText : Types.shape($0["cmd"].asString) }),
        "startedAt": .number(x.startedAt), "endedAt": .number(x.endedAt), "tookS": .number(round1(jsMax(0, took))), "failed": .bool(x.failed),
        "peakMB": (run?["peakMB"]).flatMap { $0.isNull ? JSON?.none : $0 } ?? p?["mb"] ?? .null, "peakCpu": p?["cpu"] ?? .null,
        "headroom": run.map { ["jobId": $0["id"], "type": $0["type"]] } ?? .null,
      ]
    }
    var main: [JSON] = [], subs: [String: [JSON]] = [:], order: [String] = []
    for x in items {
      let id = x.record["agentId"]
      if !id.truthy {
        if Double(main.count) < Limits.RECENT["main"].jsNum { main.append(item(x)) }
        continue
      }
      if subs[id.jsText] == nil { order.append(id.jsText) }
      if Double(subs[id.jsText]?.count ?? 0) < Limits.RECENT["sub"].jsNum { subs[id.jsText, default: []].append(item(x)) }
    }
    return ["main": .array(main), "subs": JSON(order.map { ($0, .array(subs[$0] ?? [])) })]
  }
}
