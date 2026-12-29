import Foundation

public enum Admit {
  public static let FALLBACK: JSON = ["memMB": 500, "cpu": 2, "minutes": 2, "diskMB": 100]

  public static func estOf(_ estimates: JSON, _ j: JSON) -> JSON {
    Estimate.estimateOf(estimates, j["type"].jsText, j["project"], key: j["key"].asString).or(FALLBACK)
  }

  public static func isBench(_ j: JSON) -> Bool { j["type"].asString == "bench" }

  public static func inLine(_ a: JSON, _ b: JSON) -> Double {
    let p = b["priority"].or(0).jsNum - a["priority"].or(0).jsNum
    if p != 0 && !p.isNaN { return p }
    let t = a["arrivedAt"].jsNum - b["arrivedAt"].jsNum
    if t != 0 && !t.isNaN { return t }
    return a["id"].jsNum - b["id"].jsNum
  }

  public static func floorMB(_ m: JSON, _ totalMB: Double) -> Double {
    m["floorMB"].asDouble ?? jsRound(totalMB * Limits.MEMORY_HISTORY["floorFallbackPercent"].jsNum / 100)
  }

  public static func baseRoom(_ m: JSON, _ q: JSON) -> Double? {
    guard let avail = m["steadyMB"].asDouble ?? m["availableMB"].asDouble, let bytes = m["totalBytes"].asDouble, bytes > 0 else { return nil }
    let total = bytes / 1048576
    return avail - floorMB(m, total) - total * q["reserveFreePercent"].jsNum / 100
  }

  public static func charge(_ j: JSON, _ memMB: Double) -> Double { max(0, memMB - (j["footMB"].asDouble ?? 0)) }

  public static func standing(_ j: JSON, _ estimates: JSON, _ q: JSON, _ now: Double) -> JSON {
    let usual = estOf(estimates, j)["minutes"].jsNum * 60, elapsed = (now - j["startedAt"].jsNum) / 1000
    if let age = Store.beatAge(j, now) { return ["state": "stopped", "counted": false, "forS": .number(jsRound(age))] }
    if j["ports"].truthy { return ["state": "server", "counted": false, "ports": j["ports"], "upS": .number(jsRound(elapsed))] }
    if let quiet = j["quietS"].asDouble, quiet >= q["stallSeconds"].jsNum { return ["state": "stalled", "counted": false, "forS": .number(quiet)] }
    if Report.overdueOf(elapsed, usual, .null, q)["overdue"].truthy { return ["state": "overdue", "counted": false, "overS": .number(jsRound(elapsed - usual))] }
    if estOf(estimates, j)["first"].truthy { return ["state": "first", "counted": true] }
    let line = max(q["overdueFactor"].jsNum * usual, q["overdueMinSeconds"].jsNum)
    if elapsed > usual { return ["state": "late", "counted": true, "overS": .number(jsRound(elapsed - usual)), "leftS": .number(max(0, line - elapsed))] }
    return ["state": "running", "counted": true, "leftS": .number(usual - elapsed)]
  }

  public static func standingText(_ s: JSON) -> String {
    switch s["state"].asString {
    case "stopped": return "no heartbeat for \(Format.span(s["forS"])), slot freed"
    case "server": return "server \(Servers.line(s["ports"], s["upS"]))"
    case "stalled": return "stalled \(Format.roughSpan(s["forS"])), slot freed"
    case "overdue": return "overdue by \(Format.span(s["overS"])), slot freed"
    case "first": return "duration unknown, never finished here before (not late, not stuck)"
    case "late": return "over its estimate by \(Format.span(s["overS"]))"
    default: return "about \(Format.span(s["leftS"])) left"
    }
  }

  public static func decide(waiting: [JSON] = [], running: [JSON] = [], reading: JSON, verdict: JSON, estimates: JSON = .emptyObject, limits: JSON, now: Double = nowMs()) -> JSON {
    let q = limits["queue"]
    let est = { (j: JSON) in estOf(estimates, j) }
    let line = jsSort(waiting, inLine)
    var standings = JSONObject()
    for j in running { standings[j["id"].jsText] = standing(j, estimates, q, now) }
    let counted = running.filter { standings[$0["id"].jsText]?["counted"].truthy ?? true }
    var admit: [JSON] = [], because = JSONObject(), blocked = JSONObject(), need = JSONObject()
    func hold(_ j: JSON, _ why: String, _ kind: String) { because[j["id"].jsText] = .string(why); blocked[j["id"].jsText] = .string(kind) }
    func result() -> JSON { ["admit": .array(admit), "because": .object(because), "blocked": .object(blocked), "need": .object(need), "running": .object(standings)] }
    if verdict.asString == "stop" {
      for j in line { hold(j, "the Mac says stop", "mac") }
      return result()
    }
    let m = reading["memory"], cores = reading["cpu"]["cores"].asDouble, freeGB = reading["disk"]["freeGB"].asDouble
    let charges = counted.reduce(0.0) { $0 + charge($1, est($1)["memMB"].jsNum) }
    let base = baseRoom(m, q)
    var room: Double? = base.map { $0 - charges }
    let swapping = m["swapping"].truthy
    let diskRoom: Double? = freeGB.map { ($0 - limits["stop"]["diskFreeGB"].jsNum) * 1000 }
    let roomAfter: Double? = room.map { r in r + counted.reduce(0.0) { $0 + max(est($1)["memMB"].jsNum, $1["footMB"].asDouble ?? 0) } }
    let diskAfter: Double? = diskRoom.map { r in r + counted.reduce(0.0) { $0 + est($1)["diskMB"].jsNum } }
    let bat = reading["battery"]
    let batteryHold = limits["hold"]["batteryPercent"].asDouble
    let discharging = bat["present"].truthy && bat["state"].asString == "discharging"
    let batteryLeft: Double? = discharging && (bat["minutesRemaining"].asDouble ?? 0) > 0 ? bat["minutesRemaining"].asDouble : nil
    var heavyN = counted.filter { $0["heavy"].truthy }.count
    var lightN = counted.count - heavyN
    var cpu = counted.reduce(0.0) { $0 + est($1)["cpu"].jsNum }
    let perCore = limits["light"]["overbookedPerCore"].asDouble ?? 1
    var heavyHeld = false, alone = false, benchOn = counted.contains(where: isBench)
    var starved: JSON? = nil
    func take(_ j: JSON, _ why: String) {
      admit.append(j["id"])
      because[j["id"].jsText] = .string(why)
      if j["heavy"].truthy { heavyN += 1 } else { lightN += 1 }
      if isBench(j) { benchOn = true }
      cpu += est(j)["cpu"].jsNum
      if room != nil { room! -= est(j)["memMB"].jsNum }
    }
    func busy() -> Bool { counted.count + admit.count > 0 }
    func r0(_ v: Double) -> JSON { .number(jsRound(v)) }
    for (i, j) in line.enumerated() {
      let e = est(j)
      let heavy = j["heavy"].truthy
      if let age = Store.beatAge(j, now) { hold(j, "its headroom run has not checked in for \(Format.span(age))", "stopped"); continue }
      if j["force"].truthy { take(j, "forced"); continue }
      var why: String? = nil, kind = "queue", size = false
      let bench = isBench(j)
      let eDisk = e["diskMB"].jsNum, eMem = e["memMB"].jsNum, eCpu = e["cpu"].jsNum
      if alone { why = "a job too big to share is running alone" }
      else if !heavy, let s = starved { why = "a heavy \(s["type"]) job has waited \(Format.roughSpan(s["queueWaitedS"])) for its turn, later light jobs let it go first" }
      else if heavy && heavyHeld { why = "behind an earlier heavy job" }
      else if heavy && benchOn { why = "a bench is running alone" }
      else if bench && heavyN > 0 { why = "\(heavyN) heavy job\(heavyN == 1 ? "" : "s") running, a bench runs alone" }
      else if heavy, let mh = q["maxHeavy"].asDouble, Double(heavyN) >= mh { why = "\(heavyN) heavy job\(heavyN == 1 ? "" : "s") running, at most \(mh.js) (your setting)" }
      else if !heavy, let ml = q["maxLight"].asDouble, Double(lightN) >= ml { why = "\(lightN) light jobs running, at most \(ml.js) (your setting)" }
      else if diskRoom == nil { why = "disk free unknown"; kind = "mac" }
      else if eDisk > diskAfter! {
        why = "stuck: needs \(e["diskMB"]) MB disk, \(max(0, jsRound(diskAfter!)).js) MB above the stop floor even after Headroom jobs end"; kind = "stuck"
        need[j["id"].jsText] = ["resource": "disk", "needMB": e["diskMB"], "roomMB": r0(diskRoom!), "afterMB": r0(diskAfter!)]
      }
      else if eDisk > diskRoom! {
        why = "needs \(e["diskMB"]) MB disk, \(max(0, jsRound(diskRoom!)).js) MB left above the stop floor"; kind = "mac"
        need[j["id"].jsText] = ["resource": "disk", "needMB": e["diskMB"], "roomMB": r0(diskRoom!), "afterMB": r0(diskAfter!)]
      }
      else if heavy, let bh = batteryHold, discharging, let pct = bat["percent"].asDouble, pct < bh { why = "battery \(bat["percent"])%, heavy work held below \(limits["hold"]["batteryPercent"])% (your setting)"; kind = "mac" }
      else if let left = batteryLeft, e["minutes"].jsNum + limits["stop"]["batteryMinutes"].jsNum > left { why = "battery \(left.js) min left, needs \(e["minutes"].jsNum.rounded(.up).js) + \(limits["stop"]["batteryMinutes"]) min floor"; kind = "mac" }
      else if cores == nil { why = "core count unknown"; kind = "mac" }
      else if bench && cpu + eCpu > cores! { why = "needs \(e["cpu"]) cores, Headroom jobs use \(cpu.js) of \(cores!.js), a bench runs alone"; size = true }
      else if cpu + eCpu > cores! * perCore { why = "needs \(e["cpu"]) cores, Headroom jobs already book \(cpu.js) of \((cores! * perCore).js) (\(perCore.js) per core)"; size = true }
      else if room == nil { why = "memory free unknown"; kind = "mac" }
      else if eMem > roomAfter! {
        why = "stuck: needs \(e["memMB"]) MB, room for \(max(0, jsRound(roomAfter!)).js) MB even after Headroom jobs end"; size = true; kind = "stuck"
        need[j["id"].jsText] = ["resource": "memory", "needMB": e["memMB"], "roomMB": r0(room!), "afterMB": r0(roomAfter!)]
      }
      else if case let fit = heavy && swapping ? min(room!, 0) : room!, eMem > fit {
        why = "needs \(e["memMB"]) MB, room for \(max(0, jsRound(fit)).js) MB\(heavy && swapping ? ", the Mac is swapping" : "")"; size = true; kind = busy() ? "queue" : "mac"
        need[j["id"].jsText] = ["resource": "memory", "needMB": e["memMB"], "roomMB": r0(fit), "afterMB": r0(roomAfter!)]
      }
      if let w = why, size, i == 0, !busy(), verdict.asString != "stop" {
        alone = true
        let memory = need[j["id"].jsText]?["resource"].asString == "memory"
        take(j, "alone: \(re("^stuck: | even after Headroom jobs end$", "g").replace(w, "")); nothing else of Headroom's running; \(memory ? "may swap" : "may run slow")")
        continue
      }
      guard let w = why else { take(j, "fits"); continue }
      hold(j, w, kind)
      if heavy && kind != "stuck" { heavyHeld = true }
      if heavy && kind == "queue" && starved == nil && j["queueWaitedS"].or(0).jsNum >= q["heavyPatienceSeconds"].jsNum { starved = j }
    }
    var out = result()
    let total = m["totalBytes"].asDouble.map { $0 / 1048576 }
    out["free"] = [
      "memMB": room.map { .number($0) } ?? .null, "availableMB": m["availableMB"], "steadyMB": m["steadyMB"].or(m["availableMB"]), "steadyWindowS": m["steadyWindowS"], "floorMB": total.map { .number(floorMB(m, $0)) } ?? .null,
      "reserveMB": total.map { .number($0 * q["reserveFreePercent"].jsNum / 100) } ?? .null, "chargesMB": .number(charges), "swapping": .bool(swapping),
      "cpu": .number(cpu), "cores": cores.map { .number($0) } ?? .null, "perCore": .number(perCore), "maxHeavy": q["maxHeavy"].asDouble.map { .number($0) } ?? .null,
    ]
    return out
  }

  public static func remaining(_ job: JSON, _ estimates: JSON, _ now: Double) -> Double {
    max(0, estOf(estimates, job)["minutes"].jsNum * 60 - (now - job["startedAt"].jsNum) / 1000)
  }

  public static func expectedWait(_ job: JSON, waiting: [JSON] = [], running: [JSON] = [], estimates: JSON = .emptyObject, decision: JSON, now: Double = nowMs()) -> Double? {
    if decision["admit"].array.contains(job["id"]) { return 0 }
    if decision["blocked"][job["id"].jsText].asString != "queue" { return nil }
    let st = decision["running"]
    let counted = running.filter { st[$0["id"].jsText]["counted"].truthy }
    let left = counted.map { max(0, st[$0["id"].jsText]["leftS"].jsNum) }
    if !job["heavy"].truthy { return counted.contains { st[$0["id"].jsText]["state"].asString == "first" } ? nil : left.min() ?? 0 }
    let f = decision["free"], admitted = decision["admit"].array
    let unknown = { (j: JSON) in estOf(estimates, j)["first"].truthy }
    if counted.contains(where: unknown) || waiting.contains(where: { $0["id"] != job["id"] && inLine($0, job) < 0 && unknown($0) }) { return nil }
    var busy: [(j: JSON, end: Double)] = zip(counted, left).map { ($0, $1) } + waiting.filter { admitted.contains($0["id"]) }.map { ($0, estOf(estimates, $0)["minutes"].jsNum * 60) }
    let ahead = jsSort(waiting, inLine).filter {
      $0["heavy"].truthy && $0["id"] != job["id"] && inLine($0, job) < 0 && !admitted.contains($0["id"]) && !["stuck", "stopped"].contains(decision["blocked"][$0["id"].jsText].asString ?? "")
    }
    if ahead.contains(where: { decision["blocked"][$0["id"].jsText].asString == "mac" }) { return nil }
    var mem = f["memMB"].asDouble ?? .infinity, cpu = f["cpu"].asDouble ?? 0, after = 0.0
    if f["swapping"].truthy { mem = min(mem, 0) }
    let cores = f["cores"].asDouble ?? .infinity, perCore = f["perCore"].asDouble ?? 1, maxHeavy = f["maxHeavy"].asDouble
    for w in ahead + [job] {
      let e = estOf(estimates, w), eMem = e["memMB"].jsNum, eCpu = e["cpu"].jsNum
      let times = ([after] + busy.map(\.end).filter { $0 > after }).sorted()
      let at = times.first { t in
        let gone = busy.filter { $0.end <= t }, still = busy.filter { $0.end > t }
        let m = mem + gone.reduce(0.0) { $0 + max(estOf(estimates, $1.j)["memMB"].jsNum, $1.j["footMB"].asDouble ?? 0) }
        let c = cpu - gone.reduce(0.0) { $0 + estOf(estimates, $1.j)["cpu"].jsNum } + eCpu
        let heavyN = Double(still.filter { $0.j["heavy"].truthy }.count)
        return eMem <= m && c <= cores * (isBench(w) ? 1 : perCore) && !still.contains { isBench($0.j) } && !(isBench(w) && heavyN > 0) && (maxHeavy == nil || heavyN < maxHeavy!)
      }
      guard let at else { return left.max() ?? 0 }
      busy.append((w, at + e["minutes"].jsNum * 60))
      mem -= eMem
      cpu += eCpu
      after = at
    }
    return after != 0 ? after : left.min()
  }
}
