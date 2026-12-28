import HeadroomCore

enum RoomCommand {
  static func est(_ e: JSON) -> String {
    "\(Estimate.forecast(e)), \(Format.size(e["memMB"])), \(e["cpu"]) cores, \(Format.size(e["diskMB"])) disk; estimate: \(e["basis"])"
  }

  static func roomData(_ st: JSON, _ types: TypeSet, _ limits: JSON, _ project: String) -> [JSON] {
    let now = st["now"].jsNum, waiting = st["waiting"].array, running = st["running"].array, estimates = st["estimates"], r = st["reading"]
    return (types.list + [types.other]).map { t -> JSON in
      var extra: [JSON] = []
      var n = 0
      var why: JSON = .null
      for k in 0..<20 {
        let id = Double(-1 - k)
        extra.append(["id": .number(id), "type": .string(t.name), "heavy": .bool(t.heavy), "project": .string(project), "priority": 0, "arrivedAt": .number(now + 1 + Double(k))])
        let d = Admit.decide(waiting: waiting + extra, running: running, reading: r["readings"], verdict: r["verdict"], estimates: estimates, limits: limits, now: now)
        if !d["admit"].array.contains(.number(id)) {
          why = d["because"][id.js]
          break
        }
        n += 1
      }
      return [
        "type": .string(t.name), "heavy": .bool(t.heavy), "project": .string(project), "more": .number(Double(n)), "why": n > 0 ? .null : why,
        "estimate": Estimate.estimateOf(estimates, t.name, .string(project)),
      ]
    }
  }

  static func run(_ c: CLI) throws {
    let st = try Link.look(["want": "room", "project": .string(c.here)])
    let types = roomData(st, c.types, c.limits, c.here)
    let f = st["decision"]["free"]
    let data: JSON = [
      "verdict": st["reading"]["verdict"], "reasons": st["reading"]["reasons"], "project": .string(c.here),
      "running": .number(Double(st["running"].array.count)), "waiting": .number(Double(st["waiting"].array.count)), "types": .array(types),
      "memory": [
        "roomMB": f["memMB"].isNull ? .null : .number(jsRound(f["memMB"].jsNum)), "availableMB": f["availableMB"], "steadyMB": f["steadyMB"], "steadyWindowS": f["steadyWindowS"], "floorMB": f["floorMB"],
        "floorBasis": st["reading"]["readings"]["memory"]["floorBasis"], "reserveMB": f["reserveMB"], "chargesMB": f["chargesMB"], "swapping": f["swapping"],
      ],
    ]
    let m = data["memory"]
    c.say(data, (types.map { t in
      "\(t["type"].jsText.padEnd(14)) \(t["more"])\(t["more"].jsNum == 20 ? "+" : "") more\(t["why"].truthy ? ": \(t["why"])" : "")  (\(t["heavy"].truthy ? "heavy, " : "")\(est(t["estimate"])))"
    } + [
      row("memory", m["roomMB"].isNull ? "unknown" : "room \(Format.size(m["roomMB"])): \(Format.size(m["steadyMB"])) available\(m["steadyMB"].jsNum < m["availableMB"].jsNum ? " (lowest in \(m["steadyWindowS"])s, now \(Format.size(m["availableMB"])))" : "") − floor \(Format.size(m["floorMB"])) (\(m["floorBasis"])) − Headroom jobs \(Format.size(m["chargesMB"]))\(m["reserveMB"].jsNum > 0 ? " − your margin \(Format.size(m["reserveMB"]))" : "")\(m["swapping"].truthy ? "; swapping, heavy room 0" : "")"),
      row("project", "\(c.here) (estimates from its own runs, else the guess)"),
      row("now", "\(data["running"]) running, \(data["waiting"]) waiting"),
      row("verdict", Store.verdictLine(data)),
    ]).joined(separator: "\n"))
  }
}
