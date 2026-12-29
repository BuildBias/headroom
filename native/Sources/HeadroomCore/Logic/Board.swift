import Foundation

public enum Board {
  public static func sessionRows(_ list: [JSON]) -> [JSON] {
    list.map { a in
      [
        "kind": a["kind"], "pid": a["pid"], "session": a["session"], "title": a["title"], "project": a["project"], "idle": a["idle"], "waiting": a["waiting"],
        "commands": .number(Double(a["commands"].array.count + a["subagents"].array.reduce(0) { $0 + $1["commands"].array.count })),
        "subagents": .number(Double(a["subagents"].array.count)),
        "quiet": .number(Double(a["subagents"].array.filter { $0["quiet"].truthy }.count)), "loops": a["loops"]["count"], "line": .string(Procs.sessionLine(a)),
      ]
    }
  }

  public static func stillAlive(_ rows: [JSON], _ now: Double) -> [JSON] {
    let since = isoString(now - 86400000)
    return rows.filter { $0["endedAt"].jsText >= since }.map { r -> JSON in
      [
        "id": r["id"], "type": r["type"], "label": r["label"], "project": r["project"], "session": r["session"], "endedAt": r["endedAt"],
        "procs": .array(r["leftProcs"].array.filter { Store.alive($0["pid"]) }),
      ]
    }.filter { !$0["procs"].array.isEmpty }
  }

  public static func runningRow(_ j: JSON, _ st: JSON, _ q: JSON) -> JSON {
    let now = st["now"].jsNum, estimates = st["estimates"]
    let e = Estimate.estimateOf(estimates, j["type"].jsText, j["project"], key: j["key"].asString)
    let elapsedS = jsRound((now - j["startedAt"].jsNum) / 1000)
    let o = Report.overdueOf(elapsedS, e["minutes"].or(0).jsNum * 60, .bool(e["source"].asString != "measured"), q)
    let s = st["decision"]["running"][j["id"].jsText]
    return [
      "id": j["id"], "type": j["type"], "project": j["project"], "session": j["session"], "label": j["label"], "shape": j["shape"], "heavy": .bool(j["heavy"].truthy), "forced": j["force"], "orphan": j["orphan"],
      "elapsedS": .number(elapsedS), "remainingS": s["state"].asString == "running" ? .number(jsRound(s["leftS"].jsNum)) : .null, "quietSeconds": j["quietS"],
      "overdue": .bool(o["overdue"].truthy && s["state"] != "server"), "usualS": .number(jsRound(o["usualS"].jsNum)), "usualIsGuess": o["guess"], "peakMB": j["peakMB"], "footMB": j["footMB"],
      "standing": s["state"], "counted": s["counted"], "overS": s["overS"], "standingText": s.truthy ? .string(Admit.standingText(s)) : .null,
    ]
  }

  public static func waitingRows(_ st: JSON) -> [JSON] {
    let now = st["now"].jsNum, waiting = st["waiting"].array, running = st["running"].array, estimates = st["estimates"], decision = st["decision"]
    return jsSort(waiting, Admit.inLine).enumerated().map { (i, j) -> JSON in
      let w = Admit.expectedWait(j, waiting: waiting, running: running, estimates: estimates, decision: decision, now: now)
      let id = j["id"].jsText
      return [
        "id": j["id"], "position": .number(Double(i + 1)), "type": j["type"], "project": j["project"], "session": j["session"], "label": j["label"], "priority": j["priority"],
        "waitedS": .number(jsRound((now - j["arrivedAt"].jsNum) / 1000)), "startsInS": w.map { .number(jsRound($0)) } ?? .null, "why": decision["because"][id],
        "blocked": decision["blocked"][id], "need": decision["need"][id],
      ]
    }
  }

  public static func boardData(_ st: JSON, holders: [JSON], left: [JSON], _ limits: JSON) -> JSON {
    let r = st["reading"]
    return [
      "holders": .array(holders),
      "verdict": r["verdict"],
      "reasons": r["reasons"],
      "running": .array(st["running"].array.map { runningRow($0, st, limits["queue"]) }),
      "leftBehind": .array(left),
      "waiting": .array(waitingRows(st)),
      "timesScaled": st["estimates"].entries.first?.value["factor"].or(1) ?? 1,
    ]
  }
}
