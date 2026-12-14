import Foundation

public enum Verdict {
  static func below(_ v: JSON, _ x: JSON) -> Bool {
    guard let a = v.asDouble, let b = x.asDouble else { return false }
    return a < b
  }

  public static func diskFall(_ freeGB: JSON, _ history: [JSON] = [], now: Double = nowMs(), windowMinutes: Double = 10) -> JSON {
    guard let free = freeGB.asDouble else { return .null }
    let recent = history.filter { h in
      guard let f = h["freeGB"].asDouble, !f.isNaN, let at = h["at"].asDouble else { return false }
      return at <= now && now - at <= windowMinutes * 60000
    }
    guard var top = recent.first else { return .null }
    for b in recent.dropFirst() where b["freeGB"].asDouble! > top["freeGB"].asDouble! { top = b }
    return ["gb": .number(jsRound((top["freeGB"].asDouble! - free) * 10) / 10), "minutes": .number(max(1, (now - top["at"].asDouble!) / 60000))]
  }

  public static func judge(_ r: JSON, _ limits: JSON, history: [JSON] = [], now: Double = nowMs()) -> JSON {
    let S = limits["stop"], L = limits["light"]
    var stop: [String] = [], light: [String] = [], unknown: [String] = [], notes: [String] = []
    for (k, v) in r.entries where v.isNull && k != "gpu" { unknown.append("\(k) unknown") }
    let m = r["memory"], d = r["disk"], b = r["battery"], c = r["cpu"], t = r["thermal"]

    if m.truthy {
      if m["freePercent"].isNull { unknown.append("memory free unknown") }
      if below(m["freePercent"], S["memoryFreePercent"]) { stop.append("memory \(m["freePercent"])% free") }
      else if below(m["freePercent"], L["memoryFreePercent"]) { light.append("memory \(m["freePercent"])% free") }
      if let p = m["pressureLevel"].asDouble, let s = S["pressureLevel"].asDouble, p >= s { stop.append("memory pressure critical") }
      else if let p = m["pressureLevel"].asDouble, let l = L["pressureLevel"].asDouble, p >= l { light.append("memory pressure warning") }
      if let s = m["swapUsedMB"].asDouble, let l = L["swapUsedMB"].asDouble, s > l { light.append("swap \(jsRound(s).js) MB used") }
    }
    if d.truthy {
      if below(d["freeGB"], S["diskFreeGB"]) { stop.append("disk \(d["freeGB"]) GB free") }
      else if below(d["freeGB"], L["diskFreeGB"]) { light.append("disk \(d["freeGB"]) GB free") }
      let fall = diskFall(d["freeGB"], history, now: now)
      if fall.truthy, let gb = fall["gb"].asDouble, let lim = L["diskFallGBper10min"].asDouble, gb > lim {
        let toFloor = ((d["freeGB"].asDouble ?? .nan) - (S["diskFreeGB"].asDouble ?? .nan)) / (gb / fall["minutes"].asDouble!)
        let why = "disk fell \(gb.js) GB in 10 min"
        if let floor = S["diskMinutesToFloor"].asDouble, toFloor <= floor { stop.append("\(why), \(S["diskFreeGB"]) GB floor in \(max(0, jsRound(toFloor)).js) min at this rate") }
        else { light.append(why) }
      }
    }
    if b["present"].truthy && b["state"].asString == "discharging" {
      if below(b["percent"], S["batteryPercent"]) { stop.append("battery \(b["percent"])% and discharging") }
      else if below(b["minutesRemaining"], S["batteryMinutes"]) { stop.append("battery \(b["minutesRemaining"]) min left") }
    }
    if c["cores"].truthy, let l5 = c["load"][1].asDouble, let cores = c["cores"].asDouble, let lim = L["load5PerCore"].asDouble, l5 / cores > lim {
      light.append("cpu overbooked \(toFixed(l5 / cores, 1))x for 5 minutes: anything started now will crawl")
    }
    if let pc = c["perCore"].asDouble, let lim = L["loadPerCore"].asDouble, pc > lim {
      if let ob = L["overbookedPerCore"].asDouble, pc <= ob { light.append("load \(c["load"][0]) on \(c["cores"]) cores") }
      else { light.append("cpu overbooked \(toFixed(pc, 1))x (load \(jsRound(c["load"][0].asDouble ?? .nan).js) on \(c["cores"]) cores): runs will be several times slower, expect timeouts and false test failures") }
    }
    let spin = r["leftovers"]["spinningCount"].asDouble ?? 0
    if spin >= 1 { notes.append("note: \(spin.js) process\(spin == 1 ? "" : "es") spinning for over 10 min (headroom procs)") }
    if below(t["speedLimit"], S["cpuSpeedLimit"]) { stop.append("CPU speed limited to \(t["speedLimit"])%") }
    else if below(t["speedLimit"], L["cpuSpeedLimit"]) { light.append("CPU speed limited to \(t["speedLimit"])%") }

    let blind = !m.truthy || m["freePercent"].isNull || !d.truthy
    let verdict = !stop.isEmpty ? "stop" : (!light.isEmpty || blind) ? "light" : "go"
    return ["verdict": .string(verdict), "reasons": JSON(stop + light + unknown + notes)]
  }
}
