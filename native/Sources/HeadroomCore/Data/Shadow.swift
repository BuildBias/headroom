import Foundation

public enum Shadow {
  static let MB: Double = 1048576
  static let DAY: Double = 86400000
  static let HELD: Set<String> = ["queue", "mac", "stuck"]
  static let FILE = dataRe("^[A-Za-z0-9_-]{1,64}$")

  static func round1(_ v: Double?) -> JSON { v.map { .number(jsRound($0 * 10) / 10) } ?? .null }

  public struct Lookup {
    public var medians: [String: Double]
    public var failed: [String: Double]
    public var outside: [String: Double]
    public init(medians: [String: Double] = [:], failed: [String: Double] = [:], outside: [String: Double] = [:]) {
      self.medians = medians
      self.failed = failed
      self.outside = outside
    }
  }

  public struct Ctx {
    public var waiting: [JSON]
    public var running: [JSON]
    public var reading: JSON
    public var verdict: JSON
    public var estimates: JSON
    public var limits: JSON
    public var now: Double
    public var decision: JSON
    public var look: Lookup
    public init(waiting: [JSON] = [], running: [JSON] = [], reading: JSON, verdict: JSON, estimates: JSON = .emptyObject, limits: JSON, now: Double, decision: JSON = .null, look: Lookup = Lookup()) {
      self.waiting = waiting
      self.running = running
      self.reading = reading
      self.verdict = verdict
      self.estimates = estimates
      self.limits = limits
      self.now = now
      self.decision = decision
      self.look = look
    }
  }

  public struct VariantDecision {
    public var decision: JSON
    public var memOf: (JSON) -> Double
    public var limits: JSON
  }

  public static func memoryHeld(_ d: JSON) -> [Double] {
    d["need"].keys.filter { id in d["need"][id]["resource"].asString == "memory" && HELD.contains(d["blocked"][id].jsText) && d["blocked"].has(id) }
      .map { Double($0) ?? .nan }
  }

  static func namesOf(_ dir: String) -> [String: String] {
    var out: [String: String] = [:]
    for f in Sessions.listDir(dir) ?? [] where FILE.test(f) {
      guard let text = Sessions.readUTF8(joinPath(dir, f)) else { continue }
      for r in Now.parseNames(text) where r["u"].truthy && r["name"].truthy { out[r["u"].jsText] = r["name"].jsText }
    }
    return out
  }

  public static func buildLookup(_ db: Database, _ limits: JSON) throws -> Lookup {
    var look = Lookup()
    for (type, t) in try Store.runs(db, limits).entries {
      for (p, r) in t["projects"].entries {
        let m = Estimate.median(r["ok"].array.map { $0["peakMB"] })
        if let v = m.asDouble { look.medians[Estimate.projectKey(type, .string(p))] = v }
        for (shape, x) in r["shapes"].entries {
          if let v = Estimate.median(x["ok"].array.map { $0["peakMB"] }).asDouble { look.medians[Estimate.shapeKey(type, .string(p), shape)] = v }
        }
      }
    }
    for r in try db.prepare("""
      SELECT type, project, MAX(peak_mb) AS mb FROM ledger
          WHERE NOT (status = 'done' AND exit_code = 0 AND COALESCE(instant_fail, 0) = 0) AND peak_mb > 0 GROUP BY type, project
      """).all() {
      look.failed[Estimate.projectKey(r["type"].jsText, r["project"])] = r["mb"].jsNum
    }
    let names = namesOf(joinPath(db.dir, Now.NOW_DIR))
    if !names.isEmpty {
      for c in try db.prepare("SELECT id, peak_mb AS mb FROM cmdpeaks WHERE headroom = 0 AND peak_mb > 0").all() {
        if let n = names[c["id"].jsText] { look.outside[n] = max(look.outside[n] ?? 0, c["mb"].jsNum) }
      }
    }
    return look
  }

  nonisolated(unsafe) static var cache: [String: (at: Double, look: Lookup)] = [:]
  static let cacheLock = NSLock()

  public static func lookupFor(_ db: Database, _ limits: JSON, _ now: Double = nowMs()) throws -> Lookup {
    cacheLock.lock()
    let hit = cache[db.dir]
    cacheLock.unlock()
    if let hit, now - hit.at < Limits.SHADOW["lookupSeconds"].jsNum * 1000 { return hit.look }
    let look = try buildLookup(db, limits)
    cacheLock.lock()
    cache[db.dir] = (now, look)
    cacheLock.unlock()
    return look
  }

  public static func variantMem(_ v: JSON, _ j: JSON, _ e: JSON, _ look: Lookup) -> Double? {
    let key = Estimate.projectKey(j["type"].jsText, j["project"])
    if v["estimate"].asString == "median" {
      return e["source"].asString != "measured" ? nil : e["shape"].asString.map { look.medians[Estimate.shapeKey(j["type"].jsText, j["project"], $0)] } ?? look.medians[key]
    }
    if v["estimate"].asString == "measured" {
      if e["source"].asString == "measured" { return nil }
      let peaks = [j["label"].truthy ? look.outside[j["label"].jsText] : nil, look.failed[key]].compactMap { $0 }
      return peaks.max()
    }
    return nil
  }

  public static func variantDecide(_ v: JSON, _ ctx: Ctx) -> VariantDecision {
    var lim = ctx.limits
    if v["queue"].truthy {
      var q = ctx.limits["queue"]
      for (k, x) in v["queue"].entries { q[k] = x }
      lim["queue"] = q
    }
    var mem: [String: Double] = [:]
    var ests = ctx.estimates, w = ctx.waiting, r = ctx.running
    if v["estimate"].truthy {
      func swap(_ j: JSON) -> JSON {
        let e = Admit.estOf(ctx.estimates, j)
        guard let m = variantMem(v, j, e, ctx.look) else { return j }
        let p = "\u{0}shadow\(j["id"])"
        var x = e
        x["memMB"] = .number(m)
        x["source"] = "measured"
        ests[Estimate.projectKey(j["type"].jsText, .string(p))] = x
        mem[j["id"].stringify()] = m
        var y = j
        y["project"] = .string(p)
        return y
      }
      w = ctx.waiting.map(swap)
      r = ctx.running.map(swap)
    }
    let decision = Admit.decide(waiting: w, running: r, reading: ctx.reading, verdict: ctx.verdict, estimates: ests, limits: lim, now: ctx.now)
    let estimates = ctx.estimates
    let memOf = { (j: JSON) -> Double in mem[j["id"].stringify()] ?? Admit.estOf(estimates, j)["memMB"].jsNum }
    return VariantDecision(decision: decision, memOf: memOf, limits: lim)
  }

  public static func roomAt(_ id: JSON, _ vd: VariantDecision, _ ctx: Ctx) -> JSON {
    guard var room = Admit.baseRoom(ctx.reading["memory"], vd.limits["queue"]) else { return .null }
    for j in ctx.running where vd.decision["running"][j["id"].jsText]["counted"].truthy { room -= Admit.charge(j, vd.memOf(j)) }
    for a in vd.decision["admit"].array {
      if a.jsNum == id.jsNum { break }
      room -= vd.memOf(ctx.waiting.first { $0["id"].jsNum == a.jsNum } ?? .null)
    }
    return .number(jsRound(room))
  }

  public static func shadowFor(_ ctx: Ctx, _ variants: [JSON] = Limits.SHADOW["variants"].array) -> [JSON] {
    let held = memoryHeld(ctx.decision)
    if held.isEmpty { return [] }
    var out: [JSON] = []
    for v in variants {
      let vd = variantDecide(v, ctx)
      for id in held {
        if !vd.decision["admit"].array.contains(where: { $0.jsNum == id }) { continue }
        guard let j = ctx.waiting.first(where: { $0["id"].jsNum == id }) else { continue }
        let key = jsNumber(id)
        out.append([
          "jobId": .number(id), "arrivedAt": j["arrivedAt"], "variant": v["name"], "at": .number(ctx.now), "roomMB": roomAt(.number(id), vd, ctx),
          "estMB": round1(vd.memOf(j)), "realEstMB": ctx.decision["need"][key]["needMB"], "type": j["type"], "project": j["project"], "kind": ctx.decision["blocked"][key],
        ])
      }
    }
    return out
  }

  @discardableResult
  public static func saveShadow(_ db: Database, _ list: [JSON], _ now: Double = nowMs(), _ keepMs: Double = Limits.SHADOW["keepDays"].jsNum * 86400000) throws -> Int {
    if list.isEmpty { return 0 }
    return try db.tx {
      let ins = try db.prepare("""
        INSERT OR IGNORE INTO shadow (job_id, arrived_at, variant, at, room_mb, est_mb, real_est_mb, type, project, kind)
              VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """)
      var n = 0
      for s in list {
        n += try ins.run(s["jobId"], s["arrivedAt"], s["variant"], s["at"], s["roomMB"], s["estMB"], s["realEstMB"], s["type"], s["project"], s["kind"]).changes
      }
      try db.prepare("DELETE FROM shadow WHERE at < ?").run(.number(now - keepMs))
      return n
    }
  }

  @discardableResult
  public static func shadowStep(_ db: Database, _ ctx: Ctx) throws -> Int {
    if memoryHeld(ctx.decision).isEmpty { return 0 }
    var c = ctx
    c.look = try lookupFor(db, ctx.limits, ctx.now)
    return try saveShadow(db, shadowFor(c), ctx.now)
  }

  public static func windowState(_ rows: [JSON]) -> JSON {
    if rows.isEmpty { return ["n": 0, "minFree": nil, "maxPressure": nil, "swapGrewMB": nil, "swapouts": nil] }
    func vals(_ k: String) -> [Double] { rows.map { $0[k] }.filter { !$0.isNull }.map(\.jsNum) }
    func first(_ k: String) -> Double? { rows.first { !$0[k].isNull }?[k].jsNum }
    func last(_ k: String) -> Double? { rows.last { !$0[k].isNull }?[k].jsNum }
    func delta(_ k: String) -> Double? {
      guard let a = first(k), let b = last(k) else { return nil }
      return b - a
    }
    let so = delta("swapouts")
    return [
      "n": JSON(rows.count), "minFree": vals("free_pct").isEmpty ? .null : .number(vals("free_pct").min()!),
      "maxPressure": vals("pressure").isEmpty ? .null : .number(vals("pressure").max()!),
      "swapGrewMB": round1(delta("swap_mb")), "swapouts": so == nil || so! < 0 ? .null : .number(so!),
    ]
  }

  public static func onsetMB(_ rows: [JSON], _ gapMs: Double = Limits.MEMORY_HISTORY["gapSeconds"].jsNum * 1000) -> JSON {
    func grows(_ a: JSON, _ b: JSON) -> Bool? {
      guard b["at"].jsNum - a["at"].jsNum <= gapMs, !a["swapouts"].isNull, !b["swapouts"].isNull, b["swapouts"].jsNum >= a["swapouts"].jsNum else { return nil }
      return b["swapouts"].jsNum > a["swapouts"].jsNum
    }
    let n = rows.count
    guard n >= 2, grows(rows[n - 2], rows[n - 1]) == true, !rows[n - 2]["avail_mb"].isNull else { return .null }
    if n >= 3 && grows(rows[n - 3], rows[n - 2]) == true { return .null }
    return rows[n - 2]["avail_mb"]
  }

  public static func withFloor(_ m: JSON, _ onsets: [JSON], _ since: JSON, _ windowS: Double, low: JSON = .null, settleS: Double = Limits.MEMORY_HISTORY["settleSeconds"].jsNum) -> JSON {
    var x = m
    if let a = m["availableMB"].asDouble {
      x["steadyMB"] = .number(low.asDouble.map { min($0, a) } ?? a)
      x["steadyWindowS"] = .number(settleS)
    }
    let h = Limits.MEMORY_HISTORY, p = Estimate.percentile(onsets, h["floorPercentile"].jsNum)
    if p.isNull {
      x["floorMB"] = m["totalBytes"].asDouble.map { .number(jsRound($0 / MB * h["floorFallbackPercent"].jsNum / 100)) } ?? .null
      x["floorBasis"] = .string("\(h["floorFallbackPercent"])% of memory, no swap onset yet")
    } else {
      x["floorMB"] = .number(jsRound(p.jsNum))
      x["floorBasis"] = .string("p\(h["floorPercentile"]) of \(Format.plural(Double(onsets.count), "swap onset"))")
    }
    x["swapping"] = .bool(!since.isNull && !m["swapouts"].isNull && m["swapouts"].jsNum > since.jsNum)
    x["swapWindowS"] = .number(windowS)
    return x
  }

  public static func swapOnsets(_ rows: [JSON], _ gapMs: Double = Limits.MEMORY_HISTORY["gapSeconds"].jsNum * 1000) -> JSON {
    var at: [JSON] = []
    var prevGrow = false, intervals = 0, growing = 0
    if rows.count > 1 {
      for i in 1..<rows.count {
        let a = rows[i - 1], b = rows[i]
        if b["at"].jsNum - a["at"].jsNum > gapMs { prevGrow = false; continue }
        let grow: Bool
        if !a["swapouts"].isNull && !b["swapouts"].isNull && b["swapouts"].jsNum >= a["swapouts"].jsNum {
          grow = b["swapouts"].jsNum > a["swapouts"].jsNum
        } else if !a["swap_mb"].isNull && !b["swap_mb"].isNull {
          grow = b["swap_mb"].jsNum > a["swap_mb"].jsNum
        } else {
          prevGrow = false
          continue
        }
        intervals += 1
        if grow { growing += 1 }
        if grow && !prevGrow && !a["free_pct"].isNull { at.append(a["free_pct"]) }
        prevGrow = grow
      }
    }
    return ["n": JSON(at.count), "p10": Estimate.percentile(at, 10), "median": Estimate.median(at), "intervals": JSON(intervals), "growing": JSON(growing)]
  }

  public static func shadowReport(_ db: Database, _ limits: JSON, _ now: Double = nowMs()) throws -> JSON {
    let list = try db.prepare("""
      SELECT s.job_id AS jobId, s.arrived_at AS arrivedAt, s.variant, s.at, s.room_mb AS roomMB, s.est_mb AS estMB, s.real_est_mb AS realEstMB,
          s.type, s.project, s.kind, l.id AS runId, l.started_at AS startedAt, l.duration_s AS durationS, l.peak_mb AS peakMB, l.status, l.exit_code AS exitCode
          FROM shadow s LEFT JOIN ledger l ON l.job_id = s.job_id AND l.job_arrived_at = s.arrived_at ORDER BY s.at
      """).all()
    let waiting = Set(try db.prepare("SELECT id, arrived_at FROM jobs").all().map { "\($0["id"])/\($0["arrived_at"])" })
    let mem = try db.prepare("SELECT at, free_pct, swap_mb, swapouts, pageouts, pressure FROM memhist WHERE at >= ? AND at <= ? ORDER BY at")
    var names: [String] = []
    for n in Limits.SHADOW["variants"].array.map({ $0["name"].jsText }) + list.map({ $0["variant"].jsText }) where !names.contains(n) { names.append(n) }
    let variants: [JSON] = try names.map { name in
      let rows = list.filter { $0["variant"].jsText == name }
      let jobs: [JSON] = try rows.map { s in
        let start: Double? = s["startedAt"].truthy ? (parseISO(s["startedAt"].jsText) ?? .nan) : nil
        let state = start != nil ? "ran" : waiting.contains("\(s["jobId"])/\(s["arrivedAt"])") ? "waiting" : "gone"
        let savedMin: JSON = start.map { round1(max(0, $0 - s["at"].jsNum) / 60000) } ?? .null
        let overran: JSON = start != nil && !s["peakMB"].isNull && !s["roomMB"].isNull ? .bool(s["peakMB"].jsNum > s["roomMB"].jsNum) : .null
        let until = s["at"].jsNum + (s["durationS"].isNull ? 0 : s["durationS"].jsNum * 1000)
        var x = s
        x["state"] = .string(state)
        x["savedMin"] = savedMin
        x["overran"] = overran
        x["mac"] = start == nil ? .null : windowState(try mem.all(s["at"], .number(until)))
        return x
      }
      let ran = jobs.filter { $0["state"].asString == "ran" }
      return [
        "variant": .string(name), "jobs": JSON(jobs.count), "earlier": JSON(ran.filter { $0["savedMin"].jsNum > 0 }.count),
        "savedMin": round1(ran.reduce(0) { $0 + $1["savedMin"].or(0).jsNum }), "overran": JSON(ran.filter { $0["overran"].truthy }.count),
        "waiting": JSON(jobs.filter { $0["state"].asString == "waiting" }.count), "gone": JSON(jobs.filter { $0["state"].asString == "gone" }.count), "list": .array(jobs),
      ]
    }
    let hist = try db.prepare("SELECT at, free_pct, swap_mb, swapouts, pressure FROM memhist ORDER BY at").all()
    var onset = swapOnsets(hist)
    onset["reserveFreePercent"] = limits["queue"]["reserveFreePercent"]
    return [
      "since": hist.first.map { $0["at"].truthy ? .string(isoString($0["at"].jsNum)) : .null } ?? .null, "readings": JSON(hist.count), "variants": .array(variants),
      "swapOnset": onset,
    ]
  }

  static func cols(_ rows: [[JSON]], _ right: [Int] = []) -> String {
    let w = rows[0].indices.map { i in rows.map { $0[i].jsText.jsLength }.max()! }
    return rows.map { r in
      Sessions.trimEnd(r.enumerated().map { i, c in right.contains(i) ? c.jsText.padStart(w[i]) : c.jsText.padEnd(w[i]) }.joined(separator: "  "))
    }.joined(separator: "\n")
  }

  static func dash(_ v: JSON) -> JSON { v.isNull ? "-" : v }

  public static func shadowText(_ d: JSON) -> String {
    var out = [cols([["variant", "jobs", "earlier", "saved_min", "overran", "waiting", "gone"]]
      + d["variants"].array.map { v in [v["variant"], v["jobs"], v["earlier"], v["savedMin"], v["overran"], v["waiting"], v["gone"]] }, [1, 2, 3, 4, 5, 6])]
    let over = d["variants"].array.flatMap { v in v["list"].array.filter { $0["overran"].truthy }.map { j -> JSON in
      var x = j
      x["variant"] = v["variant"]
      return x
    } }
    if !over.isEmpty {
      out.append("")
      out.append(cols([["overran", "job", "type", "project", "room_MB", "est_MB", "peak_MB", "min_free%", "swap+MB", "swapouts+", "pressure"]]
        + over.map { j in
          let mac = j["mac"]
          return [j["variant"], j["runId"], j["type"], dash(j["project"]), j["roomMB"], j["estMB"], j["peakMB"], dash(mac["minFree"]), dash(mac["swapGrewMB"]), dash(mac["swapouts"]), dash(mac["maxPressure"])]
        }, [1, 4, 5, 6, 7, 8, 9, 10]))
    }
    let s = d["swapOnset"]
    let since: JSON = d["since"].isNull ? .null : .string(d["since"].jsText.jsSlice(0, 16))
    out.append("")
    out.append(cols([["swap_onset", "n", "p10_free%", "median_free%", "growing", "reserve%", "readings", "since"],
      ["", s["n"], dash(s["p10"]), dash(s["median"]), .string("\(s["growing"])/\(s["intervals"])"), s["reserveFreePercent"], d["readings"], dash(since)]], [1, 2, 3, 5, 6]))
    return out.joined(separator: "\n")
  }
}
