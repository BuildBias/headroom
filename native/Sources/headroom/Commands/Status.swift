import Foundation
import HeadroomCore

enum StatusCommand {
  static let PRESSURE: [Double: String] = [1: "normal", 2: "warning", 4: "critical"]

  static func gb(_ b: JSON) -> String { b.isNull ? "?" : toFixed(b.jsNum / 1e9, 1) }

  static func hm(_ m: JSON, _ state: JSON) -> String {
    guard let v = m.asDouble else { return "no estimate" }
    return "\((v / 60).rounded(.down).js):\(v.truncatingRemainder(dividingBy: 60).js.padStart(2, "0")) \(state.asString == "charging" ? "to full" : "left")"
  }

  static let SHOW: [(String, (JSON) -> String)] = [
    ("memory", { m in
      let swapUsed: JSON = m["swapUsedMB"].truthy ? .number(jsRound(m["swapUsedMB"].jsNum)) : m["swapUsedMB"]
      let swapTotal: JSON = m["swapTotalMB"].truthy ? .number(jsRound(m["swapTotalMB"].jsNum)) : m["swapTotalMB"]
      let pressure = m["pressureLevel"].asDouble.flatMap { PRESSURE[$0] } ?? q(m["pressureLevel"])
      let avail = m["availableMB"].isNull ? "" : ", \(Format.size(m["availableMB"])) available, floor \(Format.size(m["floorMB"]))\(m["swapping"].truthy ? ", swapping" : "")"
      return "\(gb(m["totalBytes"])) GB, \(q(m["freePercent"]))% free\(avail), pressure \(pressure), swap \(q(swapUsed))/\(q(swapTotal)) MB"
    }),
    ("cpu", { c in "\(c["cores"]) cores (\(q(c["performanceCores"]))P+\(q(c["efficiencyCores"]))E), load \(c["load"].array.map(\.jsText).joined(separator: " ")), \(c["perCore"]) per core" }),
    ("disk", { d in "\(d["freeGB"]) GB free of \(gb(d["totalBytes"])) GB, \(d["usedPercent"])% used" }),
    ("battery", { b in b["present"].truthy ? "\(b["percent"])%, \(b["state"]), \(hm(b["minutesRemaining"], b["state"])), \(q(b["source"]))" : "none, \(q(b["source"]))" }),
    ("thermal", { t in
      let s = t["speedLimit"]
      return s.isNull ? "no CPU speed limit recorded" : s.jsNum >= 100 ? "CPU speed 100%, not throttled" : "CPU speed limited to \(s)%"
    }),
    ("network", { n in n["defaultRoute"].truthy ? "default route via \(n["interface"])" : "no default route" }),
    ("gpu", { g in "\(g["utilPercent"])%" }),
  ]

  static func mbps(_ b: JSON) -> String { toFixed(b.jsNum / 1e6, 1) }

  static func netLine(_ n: JSON) -> String {
    n["inBps"].isNull ? "unknown (\(n.truthy ? "needs a second reading" : "no reading"))" : "↓\(mbps(n["inBps"])) MB/s ↑\(mbps(n["outBps"])) MB/s"
  }

  static func text(_ result: JSON) -> String {
    let r = result["readings"], errors = result["errors"]
    func unknown(_ k: String) -> String { "unknown (\(errors[k].isNull ? "no reading" : errors[k].jsText))" }
    var lines = SHOW.map { k, f in row(k, r[k].truthy ? f(r[k]) : unknown(k)) }
    lines.append(row("net", netLine(r["network"])))
    let p = r["processes"]
    if p.truthy {
      lines.append(row("top mem", p["topMemory"].array.map { "\(short($0["name"].jsText)) \($0["rssMB"]) MB" }.joined(separator: ", ")))
      lines.append(row("top cpu", p["topCpu"].array.map { "\(short($0["name"].jsText)) \($0["cpu"])%" }.joined(separator: ", ")))
      lines.append(row("heavy", p["heavy"].entries.map { "\($0.key) \($0.value)" }.joined(separator: ", ")))
    } else { lines.append(row("processes", unknown("processes"))) }
    lines.append(row("leftovers", r["leftovers"].truthy ? "\(r["leftovers"]["summary"]) (headroom procs lists them)" : unknown("leftovers")))
    let h = result["headroom"]
    lines.append(row("headroom", h.truthy ? "\(h["running"]) running, \(h["waiting"]) waiting" : "unknown (\(result["headroomError"]))"))
    lines.append(row("verdict", Store.verdictLine(result)))
    return lines.joined(separator: "\n")
  }

  static func result(_ c: CLI) -> JSON {
    var result: JSON
    do {
      let db = try Store.open()
      result = try Store.reading(db, c.limits, fresh: true)
      let st = try db.tx { () throws -> JSON in
        try Store.sweep(db)
        return try Store.queue(db)
      }
      result["headroom"] = ["running": JSON(st["running"].array.count), "waiting": JSON(st["waiting"].array.count)]
    } catch {
      let (readings, errors) = Read.readAll(dir: Store.stateDir())
      result = ["at": .string(isoString(nowMs())), "readings": readings]
      for (k, v) in Verdict.judge(readings, c.limits).entries { result[k] = v }
      result["headroomError"] = .string("\(error)")
      if !errors.keys.isEmpty { result["errors"] = errors }
    }
    if result["readings"].isObject { result["readings"].remove("agentProcs") }
    return result
  }

  static func run(_ c: CLI) throws {
    let r = result(c)
    c.out(c.json ? r.stringify(2) : text(r))
  }
}
