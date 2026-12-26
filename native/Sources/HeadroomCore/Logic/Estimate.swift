import Foundation

public enum Estimate {
  static func sorted(_ xs: [JSON]) -> [Double] {
    xs.compactMap { $0.asDouble }.filter { !$0.isNaN }.sorted()
  }

  public static func percentile(_ xs: [JSON], _ p: Double) -> JSON {
    let s = sorted(xs)
    guard !s.isEmpty else { return .null }
    return .number(s[max(0, Int((p / 100 * Double(s.count)).rounded(.up)) - 1)])
  }

  public static func median(_ xs: [JSON]) -> JSON {
    let s = sorted(xs), m = s.count >> 1
    if s.isEmpty { return .null }
    return .number(s.count % 2 == 1 ? s[m] : (s[m - 1] + s[m]) / 2)
  }

  static func round(_ v: Double, _ d: Int = 0) -> Double {
    let p = pow(10.0, Double(d))
    return jsRound(v * p) / p
  }

  static func top(_ xs: [JSON], _ n: Int) -> JSON {
    n < 5 ? (sorted(xs).last.map { .number($0) } ?? .null) : percentile(xs, 90)
  }

  public static func nonSwap(_ r: JSON) -> JSON {
    guard let peak = r["diskPeakMB"].asDouble else { return .null }
    return .number(max(0, peak - (r["diskPeakSwapMB"].asDouble ?? 0)))
  }

  public static func estimateFor(_ type: JobType, _ runs: [JSON] = [], failed: Double = 0, calm: Double = 1.5, of: String? = nil) -> JSON {
    let guess: JSON = ["memMB": .number(type.memMB), "cpu": .number(type.cpu), "minutes": .number(type.minutes), "diskMB": .number(type.diskMB)]
    if runs.isEmpty {
      var g = guess
      g["source"] = "guess"
      g["runs"] = 0
      g["failed"] = .number(failed)
      g["basis"] = .string(failed != 0 ? "guess (\(Format.plural(failed, "failed run")))" : "guess")
      return g
    }
    let n = runs.count
    let quiet = runs.filter { r in r["loadAvg"].asDouble.map { $0 <= calm } ?? false }
    let load: JSON = !quiet.isEmpty ? .null : runs.contains { !$0["loadAvg"].isNull } ? "measured under load" : "load not recorded"
    let durations = sorted(runs.map { $0["durationS"] })
    let disk = top(runs.map(nonSwap), n)
    let cpuShares = runs.map { r -> JSON in
      let d = r["durationS"].asDouble ?? .nan
      return d > 0 ? .number(r["cpuS"].jsNum / d) : 0
    }
    let footprint = runs.filter { $0["memBasis"].asString == "footprint" }
    let mem = footprint.isEmpty ? runs : footprint
    var e: JSON = [
      "memMB": .number(round(top(mem.map { $0["peakMB"] }, mem.count).asDouble ?? type.memMB)),
      "cpu": .number(max(1, round(median(cpuShares).asDouble ?? 1, 1))),
      "minutes": .number(round(median((quiet.isEmpty ? runs : quiet).map { $0["durationS"] }).jsNum / 60, 2)),
      "diskMB": disk.isNull ? .number(type.diskMB) : .number(round(disk.asDouble!)),
      "source": "measured",
      "runs": .number(Double(n)),
      "failed": .number(failed),
      "minS": durations.count >= 2 ? .number(durations[0]) : .null,
      "maxS": durations.count >= 2 ? .number(durations.last!) : .null,
      "load": load,
      "diskGuessed": .bool(disk.isNull),
    ]
    let parts: [String?] = [
      Format.plural(n, "run") + (of.map { " of \($0)" } ?? ""),
      e["minS"].isNull ? nil : "\(Format.span(e["minS"])) to \(Format.span(e["maxS"]))",
      load.asString,
      disk.isNull ? "disk a guess" : nil,
    ]
    e["basis"] = .string(parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
    return e
  }

  public static func projectKey(_ type: String, _ project: JSON) -> String { "\(type)/\(project.isNull ? "" : project.jsText)" }

  public static func shapeKey(_ type: String, _ project: JSON, _ shape: String) -> String { "\(projectKey(type, project))/\(shape)" }

  public static func estimates(_ types: TypeSet, _ runsByType: JSON = .emptyObject, calm: Double? = nil) -> JSON {
    var out = JSONObject()
    for t in types.list + [types.other] {
      let projects = runsByType[t.name]["projects"]
      let count = { (r: JSON) -> Double in r["n"].asDouble ?? r["ok"].asArray.map { Double($0.count) } ?? 0 }
      let all = projects.entries.reduce(0.0) { $0 + count($1.value) }
      var base: JSON = ["heavy": .bool(t.heavy)]
      for (k, v) in estimateFor(t, []).entries { base[k] = v }
      base["elsewhere"] = .number(all)
      out[t.name] = base
      for (p, r) in projects.entries {
        if (r["ok"].asArray ?? []).isEmpty && !r["failed"].truthy { continue }
        var e: JSON = ["heavy": .bool(t.heavy)]
        for (k, v) in estimateFor(t, r["ok"].asArray ?? [], failed: r["failed"].asDouble ?? 0, calm: calm ?? 1.5).entries { e[k] = v }
        e["project"] = .string(p)
        e["elsewhere"] = .number(all - count(r))
        out[projectKey(t.name, .string(p))] = e
        for (shape, x) in r["shapes"].entries where !(x["ok"].asArray ?? []).isEmpty {
          var f: JSON = ["heavy": .bool(t.heavy)]
          let of = p.isEmpty ? shape : "\(shape) in \(p)"
          for (k, v) in estimateFor(t, x["ok"].array, failed: x["failed"].asDouble ?? 0, calm: calm ?? 1.5, of: of).entries { f[k] = v }
          f["project"] = .string(p)
          f["shape"] = .string(shape)
          f["elsewhere"] = .number(all - count(x))
          out[shapeKey(t.name, .string(p), shape)] = f
        }
      }
      for (key, x) in runsByType[t.name]["keys"].entries {
        let ok = x["ok"].array
        if ok.isEmpty { continue }
        var f: JSON = ["heavy": .bool(t.heavy)]
        for (k, v) in estimateFor(t, ok, failed: x["failed"].asDouble ?? 0, calm: calm ?? 1.5, of: "this exact command").entries { f[k] = v }
        f["ids"] = .array(ok.map { $0["id"] })
        f["basis"] = .string("\(f["basis"].jsText) (headroom ledger \(ok.prefix(3).map { "#\($0["id"].jsNum.js)" }.joined(separator: ", ")))")
        out["\(t.name)//\(key)"] = f
      }
    }
    return .object(out)
  }

  static func firstRun(_ e: JSON, _ type: String) -> JSON {
    var out = e
    out["minutes"] = 0
    out["usualMinutes"] = 0
    out["source"] = "guess"
    out["first"] = true
    out["runs"] = 0
    out["minS"] = .null
    out["maxS"] = .null
    out["basis"] = .string("this exact command has not finished successfully here before, so how long it takes is unknown; the memory figure is only a guess")
    return out
  }

  public static func estimateOf(_ all: JSON, _ type: String, _ project: JSON, key: String? = nil) -> JSON {
    if let key, case let k = all["\(type)//\(key)"], k["source"].asString == "measured" { return k }
    let own = all[projectKey(type, project)]
    let e = own.isNull ? all[type] : own
    if key != nil { return e.truthy ? firstRun(e, type) : e }
    if own["source"].asString == "measured" || !e.truthy || !e["elsewhere"].truthy { return e }
    let whereText = project.truthy ? project.jsText : "this project"
    var out = e
    let why = e["failed"].truthy ? "\(Format.plural(e["failed"], "failed run")) in \(whereText)" : "no runs in \(whereText) yet"
    out["basis"] = .string("guess (\(why); \(Format.plural(e["elsewhere"], "run")) elsewhere)")
    return out
  }

  public static func slowdown(_ reading: JSON, cap: Double = 5) -> Double {
    let c = reading["cpu"]
    guard c["cores"].truthy, let l = c["load"][0].asDouble, let cores = c["cores"].asDouble else { return 1 }
    return round(min(cap, max(1, l / cores)), 1)
  }

  public static func adjust(_ all: JSON, _ factor: Double) -> JSON {
    var out = JSONObject()
    for (k, e) in all.entries {
      var x = e
      let usual = e["usualMinutes"].isNull ? e["minutes"] : e["usualMinutes"]
      x["usualMinutes"] = usual
      x["minutes"] = .number(round((usual.asDouble ?? .nan) * factor, 2))
      x["factor"] = .number(factor)
      out[k] = x
    }
    return .object(out)
  }

  public static func forecast(_ e: JSON) -> String {
    if e["first"].truthy { return "duration unknown (no successful run of this exact command here yet)" }
    let f = e["factor"].asDouble ?? 1
    let usual = ((e["usualMinutes"].isNull ? e["minutes"] : e["usualMinutes"]).asDouble ?? .nan) * 60
    return f > 1 ? "about \(Format.span(usual * f)) (usual \(Format.span(usual)), Mac \(toFixed(f, 1))x overbooked)" : "about \(Format.span(usual))"
  }
}
