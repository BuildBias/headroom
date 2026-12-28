import Foundation

public struct Look {
  public var estimates: JSON = .emptyObject
  public var reading: JSON = .null
  public var limits: JSON = Limits.defaults
  public var old: [JSON] = []
  public var flipped: Set<Double> = []
  public var basis = ""
  public var top: Double = 0
  public var seats: Set<Int> = []
  public init() {}
}

public enum Change {
  case put(Int, JSON, basis: String?)
  case drop(JSON)
  case end(Int?, JSON, JSON)
  case command(JSON)
  case hint(JSON)
  case note(Int, JSON)
  case unnote(Int, JSON)
  case shadow([JSON])
  case reading(JSON, JSON)
  case sweep
  case sample(every: Double)
  case learned(Watch.Learned)

  var moves: Bool {
    switch self {
    case .put, .drop, .end: return true
    default: return false
    }
  }
}

public struct Keeper {
  public enum Event {
    case join(Int, JSON, maxWait: Double?)
    case back(Int, JSON)
    case fields(Int, JSON)
    case over(Int)
    case done(Int, JSON, JSON)
    case left(Int)
    case gone(Double)
    case seen(Look)
    case refused(Set<Int>, taken: Set<Int>, top: Double)
    case tick
  }

  public enum Effect {
    case tell(Int, JSON)
    case change(Change)
    case look(fresh: Bool)
    case shadow(Shadow.Ctx)
  }

  public struct Seat {
    public let conn: Int
    public var row: JSON
    var heard: (at: Double, every: Double)?
    var maxWait: Double?
    var polled: Double
    var back = false, given = false, began = false
    var told: (key: String, at: Double)?

    init(_ conn: Int, _ row: JSON, maxWait: Double? = nil, polled: Double) {
      self.conn = conn
      self.row = row
      self.maxWait = maxWait
      self.polled = polled
    }

    public var job: JSON {
      var r = row
      if let heard, state == "running" { (r["heartbeat"], r["beat_every"]) = (.number(heard.at), .number(heard.every)) }
      return Store.asJob(r, orphan: false)
    }

    public var id: Double { row["id"].jsNum }
    public var state: String { row["state"].jsText }
  }

  public private(set) var seats: [Seat] = []
  public private(set) var missing: [JSON]
  public private(set) var limits: JSON
  var dirty: Set<Int> = []
  var next: Double

  public init(missing: [JSON] = [], next: Double = 1, limits: JSON = Limits.defaults) {
    self.missing = missing
    self.next = next
    self.limits = limits
  }

  public var isWaiting: Bool { seats.contains { $0.state == "waiting" } }
  public var isRunning: Bool { seats.contains { $0.state == "running" } }
  public var deadline: Double? { seats.compactMap { s in s.state == "waiting" ? s.maxWait.map { s.row["arrived_at"].jsNum + $0 * 1000 } : nil }.min() }

  public static func queue(_ jobs: [JSON]) -> JSON {
    JSON(["waiting", "running", "finishing"].map { state in (state, .array(jobs.filter { $0["state"].asString == state })) })
  }

  public var jobs: [JSON] { seats.map(\.job) + missing.map { Store.asJob($0, orphan: false) } }

  var pace: Double { limits["queue"]["sampleSeconds"].jsNum * 1000 }

  func at(_ conn: Int) -> Int? { seats.firstIndex { $0.conn == conn } }

  mutating func number() -> Double {
    defer { next += 1 }
    return next
  }

  mutating func sit(_ conn: Int, _ row: JSON, maxWait: Double? = nil, _ now: Double) {
    var row = row
    row["arrived_at"] = .number(min(row["arrived_at"].asDouble ?? now, now))
    let was = missing.firstIndex { $0["pid"] == row["pid"] && $0["arrived_at"] == row["arrived_at"] }.map { missing.remove(at: $0) }
    if let was { for k in ["id", "queue_wait_s"] { row[k] = was[k] } }
    if let id = row["id"].asDouble, !jobs.contains(where: { $0["id"].asDouble == id }) { next = max(next, id + 1) } else { row["id"] = .number(number()) }
    row["heartbeat"] = 0
    seats.append(Seat(conn, row, maxWait: maxWait, polled: was == nil ? row["arrived_at"].jsNum : now))
    seats[seats.count - 1].back = was != nil
    seats[seats.count - 1].given = was?["state"].asString == "running"
  }

  public mutating func on(_ event: Event, _ now: Double) -> [Effect] {
    switch event {
    case .join(let conn, let row, let maxWait):
      sit(conn, row, maxWait: maxWait, now)
      seats[seats.count - 1].row["state"] = "waiting"
      return [.look(fresh: false)]
    case .back(let conn, let row):
      sit(conn, row, now)
      seats[seats.count - 1].began = true
      seats[seats.count - 1].heard = (now, pace)
      seats[seats.count - 1].row["beat_gap"] = 0
      return [.change(.put(conn, seats[seats.count - 1].row, basis: nil)), .look(fresh: false)]
    case .fields(let conn, let fields):
      guard let i = at(conn) else { return [] }
      var row = seats[i].row
      for (k, v) in fields.entries { row[k] = v }
      seats[i].row = row
      seats[i].heard = (now, pace)
      if !fields.has("child_pid") { dirty.insert(conn); return [] }
      seats[i].began = true
      return [.change(.put(conn, row, basis: nil))]
    case .over(let conn):
      guard let i = at(conn), seats[i].state == "running" else { return [] }
      seats[i].row["state"] = "finishing"
      return [.change(.put(conn, seats[i].row, basis: nil)), .look(fresh: true)]
    case .done(let conn, let fields, let stats):
      var row = at(conn).map { seats.remove(at: $0).row } ?? fields
      missing.removeAll { $0["pid"] == row["pid"] && $0["arrived_at"] == row["arrived_at"] }
      for (k, v) in fields.entries { row[k] = v }
      return [.change(.end(conn, row, stats)), .tell(conn, ["tell": "noted"]), .look(fresh: true)]
    case .left(let conn):
      guard let i = at(conn) else { return [] }
      let seat = seats.remove(at: i)
      return [.change(seat.began ? .end(nil, seat.row, Store.lost(seat.row, now)) : .drop(seat.row)), .look(fresh: true)]
    case .gone(let id):
      guard let i = missing.firstIndex(where: { $0["id"].asDouble == id }) else { return [] }
      let row = missing.remove(at: i)
      return [.change(row["state"].asString != "waiting" ? .end(nil, row, Store.lost(row, now)) : .drop(row)), .look(fresh: true)]
    case .refused(let conns, let taken, let top):
      next = max(next, top + 1)
      var out: [Effect] = []
      for i in seats.indices where conns.contains(seats[i].conn) {
        if taken.contains(seats[i].conn) { seats[i].row["id"] = .number(number()) }
        if seats[i].began {
          out.append(.change(.put(seats[i].conn, seats[i].row, basis: nil)))
          continue
        }
        seats[i].told = nil
        seats[i].row["state"] = "waiting"
        for k in ["started_at", "beat_gap"] { seats[i].row[k] = .null }
      }
      return out + [.look(fresh: false)]
    case .tick:
      let out = seats.filter { dirty.contains($0.conn) }.map { Effect.change(.put($0.conn, $0.row, basis: nil)) }
      dirty = []
      return out + (isRunning ? [.change(.sample(every: pace))] : [])
    case .seen(let look): return settle(look, now)
    }
  }

  mutating func settle(_ look: Look, _ now: Double) -> [Effect] {
    limits = look.limits
    next = max(next, look.top + 1)
    if seats.contains(where: { ($0.back || $0.state == "running") && !look.seats.contains($0.conn) }) { return [.look(fresh: false)] }
    var out: [Effect] = []
    func start(_ i: Int, _ basis: String?) {
      var row = seats[i].row
      row["state"] = "running"
      row["started_at"] = .number(now)
      row["beat_gap"] = 0
      seats[i].row = row
      let estimate = Estimate.estimateOf(look.estimates, row["type"].jsText, row["project"], key: row["cmd_key"].asString)
      out += [.change(.put(seats[i].conn, row, basis: basis)), .tell(seats[i].conn, ["tell": "start", "id": row["id"], "label": row["label"], "estimate": estimate])]
    }
    for i in missing.indices where look.flipped.contains(missing[i]["id"].jsNum) { missing[i]["state"] = "running" }
    for i in seats.indices where seats[i].state == "waiting" && (seats[i].given || look.flipped.contains(seats[i].id)) { start(i, nil) }
    let conns = Set(seats.filter { $0.state == "waiting" && look.seats.contains($0.conn) }.map(\.conn))
    if conns.isEmpty { return out }
    func queue() -> (waiting: [JSON], running: [JSON]) {
      let others = (look.old + missing).map { Store.asJob($0, orphan: false) }
      let all = jsSort(seats.filter { $0.state != "waiting" || conns.contains($0.conn) }.map(\.job) + others) { $0["id"].jsNum - $1["id"].jsNum }
      return (all.filter { $0["state"].asString == "waiting" }, all.filter { $0["state"].asString == "running" })
    }
    let r = look.reading, q = limits["queue"], before = queue()
    let decision = Admit.decide(waiting: before.waiting, running: before.running, reading: r["readings"], verdict: r["verdict"], estimates: look.estimates, limits: limits, now: now)
    if !Shadow.memoryHeld(decision).isEmpty {
      out.append(.shadow(Shadow.Ctx(waiting: before.waiting, running: before.running, reading: r["readings"], verdict: r["verdict"], estimates: look.estimates, limits: limits, now: now, decision: decision)))
    }
    let admitted = Set(decision["admit"].array.map(\.jsNum))
    for i in seats.indices where conns.contains(seats[i].conn) && admitted.contains(seats[i].id) { start(i, look.basis) }
    let after = queue()
    let ctx: JSON = ["now": .number(now), "waiting": .array(after.waiting), "running": .array(after.running), "estimates": look.estimates, "decision": decision]
    for i in seats.indices.reversed() where conns.contains(seats[i].conn) && seats[i].state == "waiting" {
      let conn = seats[i].conn, key = seats[i].row["id"].jsText, why = decision["because"][key]
      if decision["blocked"][key].asString == "queue" {
        seats[i].row["queue_wait_s"] = .number(seats[i].row["queue_wait_s"].or(0).jsNum + (now - seats[i].polled) / 1000)
        dirty.insert(conn)
      }
      seats[i].polled = now
      let job = seats[i].job, waited = (now - job["arrivedAt"].jsNum) / 1000
      if let most = seats[i].maxWait, waited >= most {
        out += [.change(.drop(seats[i].row)), .tell(conn, ["tell": "gaveup", "waited": .number(waited), "held": .string(Run.heldBy(job, ctx)), "why": why.or("not admitted")])]
        seats.remove(at: i)
        continue
      }
      let shown = Run.shownKey(job, ctx)
      if let told = seats[i].told, told.key == shown, now - told.at < q["statusEverySeconds"].jsNum * 1000 { continue }
      let hold: JSON = ["tell": "hold", "id": job["id"], "lines": JSON(Run.waitLines(job, ctx)), "why": why, "jobs": decision["need"][key]["resource"].asString == "memory" ? .array(after.waiting + after.running) : .null]
      out += (seats[i].told == nil ? [.change(.put(conn, seats[i].row, basis: nil))] : []) + [.tell(conn, hold)]
      seats[i].told = (shown, now)
    }
    return out
  }
}

public struct Saved {
  public var more: [Int: JSON] = [:]
  public var refused: Set<Int> = []
  public var taken: Set<Int> = []
  public var top: Double = 0
  public init() {}
}

public struct Promises {
  public private(set) var changes: [Change] = []
  var tells: [(Int, JSON)] = [], saving: [(Int, JSON)]?
  public init() {}

  var old = 0

  public var isRetry: Bool { old > 0 && changes.count == old && tells.isEmpty }
  public var isEmpty: Bool { changes.isEmpty && tells.isEmpty && saving == nil }

  public mutating func add(_ change: Change) { changes.append(change) }
  public mutating func forget(_ conn: Int) { tells.removeAll { $0.0 == conn }; saving?.removeAll { $0.0 == conn } }
  public mutating func hold(_ conn: Int, _ tell: JSON) { tells.append((conn, tell)) }

  public mutating func begin() -> [Change]? {
    if saving != nil || changes.isEmpty && tells.isEmpty { return nil }
    defer { (changes, tells, old) = ([], [], 0) }
    saving = tells
    return changes
  }

  public mutating func failed(_ batch: [Change], _ why: String, began: Set<Int>) -> [(Int, JSON)] {
    let kept = batch.filter {
      switch $0 {
      case .end, .drop, .command: return true
      case .put(let conn, _, _): return began.contains(conn)
      default: return false
      }
    }
    changes = kept + changes
    old = kept.count
    defer { saving = nil }
    return Set((saving ?? []).map(\.0)).map { ($0, ["tell": "fail", "error": .string(why)]) }
  }

  public mutating func saved(_ report: Saved) -> [(Int, JSON)] {
    defer { saving = nil }
    changes.removeAll { if case .put(let conn, _, _) = $0 { return report.refused.contains(conn) } else { return false } }
    tells.removeAll { report.refused.contains($0.0) }
    return (saving ?? []).filter { !report.refused.contains($0.0) }.map { conn, tell in
      var out = tell
      for (k, v) in report.more[conn]?.entries ?? [] { out[k] = v }
      return (conn, out)
    }
  }
}
