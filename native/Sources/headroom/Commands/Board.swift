import HeadroomCore

enum BoardCommand {
  static func text(_ b: JSON, _ notes: [String]) -> String {
    var lines: [String] = []
    func label(_ j: JSON) -> String { j["label"].truthy ? "\(j["label"])  " : "" }
    func proj(_ j: JSON) -> String { j["project"].isNull ? "?" : j["project"].jsText }
    for j in b["running"].array {
      let isServer = j["standing"].asString == "server"
      let state = isServer ? j["standingText"].jsText : "\(Format.span(j["elapsedS"])) elapsed, \(j["standingText"].truthy ? j["standingText"].jsText : "about \(Format.span(j["remainingS"])) left")"
      let quiet = j["quietSeconds"].truthy && !isServer && j["standing"].asString != "stalled" ? "  quiet for \(Format.roughSpan(j["quietSeconds"]))" : ""
      lines.append(row("running", "\(label(j))\(j["type"])  \(proj(j))  \(sid(j["session"]))  \(state)\(quiet)\(j["orphan"].truthy ? "  (headroom run gone, command still running)" : "")\(j["forced"].truthy ? "  forced" : "")"))
    }
    for s in b["servers"].array where s["id"].isString { lines.append(row("server", "\(label(s)) \(proj(s))  \(sid(s["session"]))  \(Servers.line(s["ports"], s["elapsedS"]))")) }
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
    var b = try Link.look(["want": "board"])
    let list = b["notes"].array, now = b["now"].jsNum
    b.remove("now")
    b["notes"] = .array(list.map { Notes.noteJson($0, now) })
    let lines = Notes.noteLines(list, 5, now).enumerated().map { i, l in i < list.count && i < 5 ? "\(Notes.scope(list[i])): \(l)" : l }
    c.say(b, text(b, lines))
  }
}
