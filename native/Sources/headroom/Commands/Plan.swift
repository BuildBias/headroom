import Foundation
import HeadroomCore

enum PlanCommand {
  static func est(_ e: JSON) -> String {
    "\(Estimate.forecast(e)), \(Format.size(e["memMB"])), \(e["cpu"]) cores, \(Format.size(e["diskMB"])) disk; estimate: \(e["basis"])"
  }

  static func planEffect(_ st: JSON, _ e: JSON, _ limits: JSON, _ free: JSON = .null) -> JSON {
    let r = st["reading"]["readings"]
    let m = r["memory"]
    let roomNow: JSON = Admit.baseRoom(m, limits["queue"]).map { .number(jsRound($0 - free["chargesMB"].or(0).jsNum)) } ?? .null
    let roomAfter: JSON = roomNow.isNull ? .null : .number(roomNow.jsNum - e["memMB"].jsNum)
    let disk = Report.diskEffect(r["disk"]["freeGB"].asDouble, e["diskMB"].asDouble, limits)
    var risks: [String] = []
    if st["reading"]["verdict"].asString == "stop" { risks.append("the Mac says stop: nothing starts until that clears") }
    if disk["crosses"].truthy { risks.append("would leave under \(disk["limitGB"]) GB free disk") }
    if disk["nowGB"].isNull { risks.append("free disk unknown") }
    if m["swapping"].truthy { risks.append("the Mac is swapping") }
    if !roomAfter.isNull && roomAfter.jsNum < 0 { risks.append("needs \(Format.size(e["memMB"])), room \(Format.size(Swift.max(0, roomNow.jsNum)))") }
    if roomNow.isNull { risks.append("memory free unknown") }
    if e["source"].asString == "guess" { risks.append(e["first"].truthy ? "never finished here: duration unknown, memory is a guess" : e["failed"].truthy ? "estimate is a guess (\(e["failed"]) failed runs, none successful)" : "estimate is a guess") }
    else if e["runs"] == 1 { risks.append("estimate is from 1 run") }
    if e["load"].truthy { risks.append("duration \(e["load"])") }
    if e["diskGuessed"].truthy { risks.append("disk estimate is a guess") }
    if let perCore = r["cpu"]["perCore"].asDouble, perCore > limits["light"]["loadPerCore"].jsNum { risks.append("Mac overbooked (\(toFixed(perCore, 1))x): timings unreliable") }
    return [
      "memory": [
        "freePercentNow": m["freePercent"], "availableMB": m["availableMB"], "floorMB": m["floorMB"], "floorBasis": m["floorBasis"], "swapping": .bool(m["swapping"].truthy),
        "roomMBNow": roomNow, "roomMBAfterStart": roomAfter, "estimateMB": e["memMB"],
      ],
      "disk": ["freeGBNow": disk["nowGB"], "freeGBAtPeak": disk["atPeakGB"], "crosses": disk["crosses"], "limitGB": disk["limitGB"].or(.null), "estimateMB": e["diskMB"]],
      "duration": ["usualS": .number(jsRound(e["usualMinutes"].or(e["minutes"]).jsNum * 60)), "expectedS": .number(jsRound(e["minutes"].jsNum * 60)), "slowdown": e["factor"].or(1), "text": .string(Estimate.forecast(e))],
      "risks": JSON(risks),
    ]
  }

  static func run(_ c: CLI) throws {
    let i = c.flags.firstIndex(of: "--")
    let command = (i.map { Array(c.flags[($0 + 1)...]) } ?? c.flags.filter { $0 != "--json" }).joined(separator: " ")
    if command.isEmpty { c.fail("plan needs a command after --"); return }
    let types = c.types, limits = c.limits, here = c.here
    let hit = Types.locate(command, types)
    let type = hit?.type ?? types.other
    let db = try Store.open()
    let st = try Run.step(db, limits, types, nil, admit: false)
    let now = st["now"].jsNum
    var notes: [JSON] = []
    var instant = 0
    let minutes = limits["queue"]["instantFailWindowMinutes"]
    do {
      try Notes.touch(db, now)
      notes = try Notes.active(db, project: .string(here), now: now)
      instant = try Store.instantFails(db, .string(here), now - minutes.jsNum * 60000).count
    } catch {}
    let shape = Types.shape(hit?.text ?? command)
    let cwd = FileManager.default.currentDirectoryPath
    let key = Hook.seenKey(command, cwd, hit)
    let me: JSON = ["id": -1, "type": .string(type.name), "heavy": .bool(type.heavy), "project": .string(here), "priority": 0, "arrivedAt": .number(now), "shape": JSON(shape), "key": JSON(key)]
    let all = st["waiting"].array + [me]
    let running = st["running"].array
    let decision = Admit.decide(waiting: all, running: running, reading: st["reading"]["readings"], verdict: st["reading"]["verdict"], estimates: st["estimates"], limits: limits, now: now)
    let admitted = decision["admit"].array.contains(-1)
    let w = Admit.expectedWait(me, waiting: all, running: running, estimates: st["estimates"], decision: decision, now: now)
    let e = Store.withCommand(Estimate.estimateOf(st["estimates"], type.name, .string(here), key: key), Store.commandId(db, key))
    let effect = planEffect(st, e, limits, decision["free"])
    let sees = Hook.hookSees(command)
    var data: JSON = ["command": .string(command.jsSlice(0, 60))]
    for (k, v) in Types.describe(type).entries { data[k] = v }
    data["project"] = .string(here)
    data["matched"] = .bool(hit != nil)
    data["hookSees"] = .bool(sees)
    data["estimate"] = e
    data["admitNow"] = .bool(admitted)
    if decision["because"].has("-1") { data["why"] = decision["because"]["-1"] }
    data["waitS"] = w.map { .number(jsRound($0)) } ?? .null
    data["effect"] = effect
    data["verdict"] = st["reading"]["verdict"]
    data["reasons"] = st["reading"]["reasons"]
    data["instantFailures"] = ["count": JSON(instant), "minutes": minutes]
    data["notes"] = .array(notes.map { Notes.noteJson($0, now) })
    let why = data.has("why") ? data["why"].jsText : "undefined"
    func mem(_ v: JSON) -> String { v.isNull ? "unknown" : Format.size(v) }
    func gbv(_ v: JSON) -> String { v.isNull ? "unknown" : "\(v) GB" }
    let risks = effect["risks"].array.map(\.jsText)
    var lines = [
      row("type", "\(type.name)\(type.heavy ? " (heavy)" : "")\(hit != nil ? "" : " (no match: the hook ignores it; headroom run treats it as other)")"),
      row("estimate", est(e)),
      row("now", admitted ? "would start now (\(why))" : "would wait: \(why); estimated wait \(w == nil ? "unknown" : "\(Format.span(w))\(w != 0 ? Run.slowNote(st["estimates"]) : "")")"),
      row("effect", "memory room \(mem(effect["memory"]["roomMBNow"])) now (\(mem(effect["memory"]["availableMB"])) available, floor \(mem(effect["memory"]["floorMB"]))), \(mem(effect["memory"]["roomMBAfterStart"])) after it starts; disk \(gbv(effect["disk"]["freeGBNow"])) free now, about \(gbv(effect["disk"]["freeGBAtPeak"])) at its peak\(effect["disk"]["crosses"].truthy ? " (under the \(effect["disk"]["limitGB"]) GB \(effect["disk"]["crosses"]) limit)" : "")"),
      row("risks", risks.isEmpty ? "none known" : risks.joined(separator: "; ")),
    ]
    if hit != nil && !sees { lines.append(row("hook", "does not see this command (no built-in keyword in it): run it through headroom run yourself")) }
    lines.append(row("queue", "\(running.count) running, \(st["waiting"].array.count) waiting"))
    if instant >= 2 { lines.append(row("failures", Report.instantHereText(JSON(instant), minutes))) }
    lines += Notes.noteLines(notes, 3, now).map { row("note", $0) }
    lines.append(row("verdict", Store.verdictLine(data)))
    c.say(data, lines.joined(separator: "\n"))
  }
}
