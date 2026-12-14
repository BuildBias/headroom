import HeadroomCore

enum BoardCommand {
  static func step(_ db: Database, _ c: CLI) throws -> JSON {
    let r = try Store.reading(db, c.limits)
    return try db.tx {
      let now = nowMs()
      try Store.sweep(db, now)
      let q = try Store.queue(db)
      let waiting = q["waiting"].array, running = q["running"].array
      let estimates = Estimate.adjust(try Store.loadEstimates(db, c.types, c.limits), Estimate.slowdown(r["readings"], cap: c.limits["queue"]["maxSlowdown"].jsNum))
      let decision = Admit.decide(waiting: waiting, running: running, reading: r["readings"], verdict: r["verdict"], estimates: estimates, limits: c.limits, now: now)
      return ["now": .number(now), "waiting": .array(waiting), "running": .array(running), "estimates": estimates, "decision": decision, "reading": r, "state": nil]
    }
  }

  static func text(_ b: JSON, _ notes: [String]) -> String {
    var lines: [String] = []
    func label(_ j: JSON) -> String { j["label"].truthy ? "\(j["label"])  " : "" }
    func proj(_ j: JSON) -> String { j["project"].isNull ? "?" : j["project"].jsText }
    for j in b["running"].array {
      let state = j["overdue"].truthy
        ? "overdue: \(Format.span(j["elapsedS"])), usual \(Format.roughSpan(j["usualS"]))\(j["usualIsGuess"].truthy ? " (usual is a guess)" : ""), it may be stuck in a loop"
        : "\(Format.span(j["elapsedS"])) elapsed, about \(Format.span(j["remainingS"])) left"
      let quiet = j["quietSeconds"].truthy ? "  quiet for \(Format.roughSpan(j["quietSeconds"]))" : ""
      lines.append(row("running", "\(label(j))\(j["type"])  \(proj(j))  \(sid(j["session"]))  \(state)\(quiet)\(j["orphan"].truthy ? "  (headroom run gone, command still running)" : "")\(j["forced"].truthy ? "  forced" : "")"))
    }
    if b["running"].array.isEmpty { lines.append(row("running", "none")) }
    for j in b["waiting"].array {
      let s = j["startsInS"]
      let starts = s.isNull ? "unknown" : s.jsNum == 0 ? "now" : "in about \(Format.span(s))"
      lines.append(row("waiting", "\(j["position"]). \(label(j))\(j["type"])  \(proj(j))  \(sid(j["session"]))  waited \(Format.span(j["waitedS"])), starts \(starts): \(j["why"])"))
    }
    if b["waiting"].array.isEmpty { lines.append(row("waiting", "none")) }
    for l in b["leftBehind"].array {
      lines.append(row("left", "behind by #\(l["id"]) \(l["label"].truthy ? "\(l["label"]), " : "")\(l["type"]) in \(proj(l)) \(sid(l["session"])), still running: \(Report.procList(l["procs"].array))"))
    }
    if b["timesScaled"].jsNum > 1 && (!b["running"].array.isEmpty || !b["waiting"].array.isEmpty) {
      lines.append(row("times", "scaled \(toFixed(b["timesScaled"].jsNum, 1))x for the CPU load (capped at 5x)"))
    }
    for a in b["sessions"].array { lines.append(row("session", a["line"].jsText)) }
    for l in notes { lines.append(row("note", l)) }
    lines.append(row("verdict", Store.verdictLine(b)))
    return lines.joined(separator: "\n")
  }

  static func run(_ c: CLI) throws {
    let db = try Store.open()
    let st = try step(db, c)
    var b = try Board.boardData(st, db, c.limits)
    b["sessions"] = .array(Board.sessionRows(Board.agentList(st["reading"], db.dir, st["waiting"].array + st["running"].array)))
    var list: [JSON] = []
    do {
      try Notes.touch(db)
      list = try Notes.active(db, everything: true)
    } catch {}
    let now = nowMs()
    b["notes"] = .array(list.map { Notes.noteJson($0, now) })
    let lines = Notes.noteLines(list, 5, now).enumerated().map { i, l in i < list.count && i < 5 ? "\(Notes.scope(list[i])): \(l)" : l }
    c.say(b, text(b, lines))
  }
}
