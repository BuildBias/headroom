import Foundation

public enum Report {
  static func x(_ v: Double) -> String { "\(toFixed(v, 1))x" }

  static func growth(_ name: String, _ mb: JSON) -> String {
    guard let v = mb.asDouble else { return "\(name) not measured (folder too large to size quickly)" }
    return v < 0 ? "\(name) shrank \(Format.size(-v))" : "\(name) grew \(Format.size(v))"
  }

  static func watchGrowth(_ r: JSON) -> [String] { r["watchGrew"].entries.map { growth($0.key, $0.value) } }

  static func joinTruthy(_ parts: [String?], _ sep: String) -> String { parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: sep) }

  public static func tempText(_ r: JSON, _ keepHours: JSON = 24) -> String? {
    if !r["tmpState"].truthy { return nil }
    let keep = keepHours.isNull ? "24" : keepHours.jsText
    let what = r["tmpFiles"].truthy ? "left \(r["tmpAtLeast"].truthy ? "at least " : "")\(Format.size(r["tmpLeftMB"])) in \(Format.plural(r["tmpFiles"], "temp file"))" : "left nothing in temp"
    switch r["tmpState"].jsText {
    case "removed": return "\(what) (removed)"
    case "kept": return "\(what), kept \(keep)h at \(r["tmpPath"])"
    case "kept, still in use": return "\(what), kept while its processes run and \(keep)h after, at \(r["tmpPath"])"
    default: return "\(what), \(r["tmpState"]) at \(r["tmpPath"])"
    }
  }

  public static func diskText(_ r: JSON) -> String {
    guard let peak = r["diskPeakMB"].asDouble else { return "disk peak not measured" }
    let swap = min(peak, r["diskPeakSwapMB"].or(0).jsNum)
    return "disk peak \(Format.size(peak)) (whole Mac\(swap > 0 ? "; \(Format.size(swap)) of it swap growth" : ""))"
  }

  public static func diskEffect(_ freeGB: Double?, _ diskMB: Double?, _ limits: JSON) -> JSON {
    guard let freeGB, let diskMB else { return ["nowGB": JSON(freeGB), "atPeakGB": nil, "crosses": nil] }
    let atPeakGB = jsRound((freeGB - diskMB / 1000) * 10) / 10
    let crosses: String? = atPeakGB < limits["stop"]["diskFreeGB"].jsNum ? "stop" : atPeakGB < limits["light"]["diskFreeGB"].jsNum ? "light" : nil
    return ["nowGB": .number(freeGB), "atPeakGB": .number(atPeakGB), "crosses": JSON(crosses), "limitGB": crosses.map { limits[$0]["diskFreeGB"] } ?? .null]
  }

  public static func overdueOf(_ elapsedS: Double, _ usualS: Double, _ guess: JSON, _ q: JSON) -> JSON {
    let overdue = usualS > 0 && elapsedS > q["overdueFactor"].jsNum * usualS && elapsedS >= q["overdueMinSeconds"].jsNum
    return ["overdue": .bool(overdue), "elapsedS": .number(elapsedS), "usualS": .number(usualS), "ratio": usualS > 0 ? .number(elapsedS / usualS) : .null, "guess": guess]
  }

  public static func overdueText(_ o: JSON, _ verb: String = "running") -> String {
    "\(verb) \(o["ratio"].jsNum.rounded(.down).js)x longer than usual (\(Format.roughSpan(o["elapsedS"])), usual \(Format.roughSpan(o["usualS"]))\(o["guess"].truthy ? "; usual is a guess" : "")): it may be stuck in a loop"
  }

  public static func procList(_ list: [JSON], _ max: Int = 5) -> String {
    let shown = list.prefix(max).map { "\($0["name"]) (pid \($0["pid"]))" }.joined(separator: ", ")
    return list.count > max ? "\(shown) and \(list.count - max) more" : shown
  }

  public static func leftBehind(_ r: JSON) -> JSON {
    if r["tmpLeftMB"].isNull && r["cwdGrewMB"].isNull { return .null }
    return .number(r["tmpLeftMB"].or(0).jsNum + max(0, r["cwdGrewMB"].or(0).jsNum))
  }

  public static func warnings(_ r: JSON, _ ctx: JSON) -> [String] {
    var w: [String] = []
    let limits = ctx["limits"], q = limits["queue"]
    let freeGB = ctx["freeGB"].asDouble
    let stopGB = limits["stop"]["diskFreeGB"], lightGB = limits["light"]["diskFreeGB"]
    if let f = freeGB, f < stopGB.jsNum { w.append("free disk now \(f.js) GB, under the \(stopGB) GB stop limit") }
    else if let f = freeGB, f < lightGB.jsNum { w.append("free disk now \(f.js) GB, under the \(lightGB) GB light limit") }
    let usual = r["estMinutes"].jsNum * 60
    let guess = !r["estBasis"].truthy || r["estBasis"].jsText.hasPrefix("guess")
    let load = r["loadAvg"].or(1).jsNum
    let o = overdueOf(r["durationS"].jsNum, usual * min(q["maxSlowdown"].jsNum, load.isNaN ? .nan : max(1, load)), .bool(guess), q)
    let dur = r["durationS"].jsNum
    let isServer = r["server"].truthy
    if !isServer && !r["estMinutes"].isNull && o["overdue"].truthy { w.append(overdueText(o, "ran")) }
    else if !isServer && !guess && usual > 0 && dur > 2 * usual { w.append("took \(x(dur / usual)) its usual time") }
    if !r["estMemMB"].isNull {
      let peak = r["peakMB"].jsNum, est = r["estMemMB"].jsNum
      if peak > est * 1.1 && peak > est + 50 { w.append("peak memory \(Format.size(r["peakMB"])) above the \(Format.size(r["estMemMB"])) estimate") }
    }
    if !isServer && !r["quietMaxS"].isNull && r["quietMaxS"].jsNum >= q["stallSeconds"].jsNum { w.append("looked stalled for \(Format.roughSpan(r["quietMaxS"]))") }
    let left = r["leftProcs"].array
    if !left.isEmpty { w.append("this command left \(left.count) process\(left.count == 1 ? "" : "es") running: \(procList(left)) (Headroom leaves them alone; headroom board lists them)") }
    if r["tmpState"].truthy && !["removed", "kept"].contains(r["tmpState"].jsText) { w.append("temp folder kept on disk: \(r["tmpPath"]) (headroom residue --clean-headroom-tmp removes it once nothing uses it)") }
    if r["signal"].truthy && r["stoppedBy"].truthy { w.append("ended by signal \(r["signal"]) after \(r["stoppedBy"]) reached headroom run") }
    else if r["signal"].truthy { w.append("ended by signal \(r["signal"]), not sent by Headroom") }
    return w
  }

  public static func isInstant(_ r: JSON, _ q: JSON) -> Bool {
    guard let est = r["estMinutes"].asDouble else { return false }
    let usualS = est * 60
    return !r["exitCode"].isNull && r["exitCode"] != 0 && !r["stoppedBy"].truthy && !r["durationS"].isNull
      && r["durationS"].jsNum <= q["instantFailSeconds"].jsNum && (usualS == 0 || r["durationS"].jsNum < 0.1 * usualS)
  }

  public static let INVITE_NOTE = "headroom: if the folder is broken for everyone, tell the others: headroom note \"<what is broken and until when>\""

  public static func instantOthersText(_ others: [JSON], _ minutes: JSON) -> String {
    let sessions = Set(others.map { $0["session"].isNull ? "#\($0["id"])" : $0["session"].jsText }).count
    let shown = others.suffix(3).map { "#\($0["id"]) session \($0["session"].truthy ? $0["session"].jsText.jsSlice(0, 8) : "unknown")" }.joined(separator: ", ")
    let more = others.count > 3 ? " and \(others.count - 3) earlier" : ""
    return "\(Format.plural(others.count, "instant failure")) here in the last \(minutes) min from \(Format.plural(sessions, "session")) (\(shown)\(more)): likely the folder's state, not only your change"
  }

  public static func instantHereText(_ n: JSON, _ minutes: JSON) -> String { "\(n) runs failed instantly here in the last \(minutes) min: the folder may be mid-edit" }

  public static func endLines(_ r: JSON, _ ctx: JSON) -> [String] {
    let limits = ctx["limits"]
    let usual: String? = r["estMinutes"].isNull ? nil : r["estMinutes"].jsNum == 0 ? "no earlier successful run to compare with" : "\(r["estBasis"].isString && r["estBasis"].jsText.hasPrefix("guess") ? "guess" : "usual") \(Format.span(r["estMinutes"].jsNum * 60))"
    let mac: String? = !r["loadAvg"].isNull && r["loadAvg"].jsNum > 1 ? "Mac \(x(r["loadAvg"].jsNum)) overbooked" : nil
    let basis = r["estBasis"].isString ? r["estBasis"].jsText : ""
    let command: String? = basis.range(of: "\\[command \\d+\\]$", options: .regularExpression).map { String(basis[$0].dropFirst().dropLast()) }
    let note = joinTruthy([command, usual, mac], "; ")
    let exit = r["exitCode"].truthy ? ", exit \(r["exitCode"])\(r["signal"].truthy ? " (\(r["signal"]))" : "")" : ""
    var lines: [String]
    if r["instantFail"].truthy {
      let others = r["instantOthers"].array
      lines = [
        "headroom: \(r["type"]) failed after \(Format.span(r["durationS"]))\(usual.map { " (\($0))" } ?? ""): it probably never started; read its first error lines above",
        others.isEmpty ? nil : "headroom: \(instantOthersText(others, limits["queue"]["instantFailWindowMinutes"].or(15)))",
        INVITE_NOTE,
      ].compactMap { $0 }.filter { !$0.isEmpty }
    } else {
      let cores = r["coresUsed"].isNull ? "?" : r["coresUsed"].jsText
      lines = ["headroom: \(r["type"]) took \(Format.span(r["durationS"]))\(note.isEmpty ? "" : " (\(note))"), peak \(Format.size(r["peakMB"])), \(cores) cores, waited \(Format.span(r["waitedS"]))\(exit)"]
    }
    let parts: [String?] = [diskText(r), tempText(r, limits["queue"]["tmpKeepHours"]), growth("folder", r["cwdGrewMB"])] + watchGrowth(r)
    lines.append("headroom: \(joinTruthy(parts, ", "))")
    let w = warnings(r, ctx)
    if !w.isEmpty { lines.append("headroom: attention: \(w.joined(separator: "; "))") }
    return lines
  }

  static func when(_ iso: JSON) -> String {
    guard iso.truthy else { return "?" }
    var s = iso.jsText.jsSlice(0, 16)
    if let t = s.range(of: "T") { s.replaceSubrange(t, with: " ") }
    return s + "Z"
  }

  static func ms(_ m: JSON) -> String {
    guard !m.isNull else { return "?" }
    let v = m.jsNum
    return v < 1000 ? "\(m) ms" : "\(toFixed(v / 1000, 1))s"
  }

  public static func lastText(_ list: [JSON]) -> String {
    if list.isEmpty { return "no finished runs yet" }
    return list.map { r -> String in
      var head = "#\(r["id"]) \(r["label"].truthy ? "\(r["label"])  " : "")\(r["type"])  \(r["project"].isNull ? "?" : r["project"].jsText)  \(r["session"].truthy ? r["session"].jsText.jsSlice(0, 8) : "-")  ended \(when(r["endedAt"]))  \(r["status"])"
      head += r["exitCode"].isNull ? "" : " exit \(r["exitCode"])"
      head += r["signal"].truthy ? " (\(r["signal"]))" : ""
      head += r["stoppedBy"].truthy ? ", stopped by \(r["stoppedBy"]) sent to headroom run" : ""
      head += r["instantFail"].truthy ? ", failed instantly" : ""
      head += r["forced"].truthy ? "  forced" : ""
      let load = r["loadStart"].isNull ? "load not recorded" : "Mac load \(x(r["loadStart"].jsNum)) per core at start, \(x(r["loadAvg"].or(r["loadStart"]).jsNum)) average"
      let est = r["estMinutes"].isNull ? "" : r["estMinutes"].jsNum == 0 ? "; there was no earlier successful run to compare with" : "; estimate was \(Format.span(r["estMinutes"].jsNum * 60)), \(Format.size(r["estMemMB"])) (\(r["estBasis"]))"
      let quiet = r["quietMaxS"].truthy ? ", longest quiet \(Format.roughSpan(r["quietMaxS"]))" : ""
      let cores: String = !r["coresUsed"].isNull ? r["coresUsed"].jsText : r["durationS"].truthy ? (jsRound(r["cpuS"].jsNum / r["durationS"].jsNum * 10) / 10).js : "?"
      let cpuS = r["cpuS"].isNull ? "?" : r["cpuS"].jsText
      var lines = [head, "  took \(Format.span(r["durationS"])), waited \(Format.span(r["waitedS"])), peak \(Format.size(r["peakMB"])), \(cores) cores, \(cpuS) CPU s\(quiet); \(load)\(est)"]
      if !r["diskPeakMB"].isNull || r["tmpState"].truthy || !r["cwdGrewMB"].isNull {
        let swap = r["swapGrewMB"].isNull ? "swap growth unknown" : "swap grew \(Format.size(r["swapGrewMB"])) over the run"
        let parts: [String?] = [diskText(r), swap, tempText(r), growth("folder", r["cwdGrewMB"])] + watchGrowth(r)
        let mm = r["measureMs"]
        let m = mm.truthy ? "; sizing took du \(ms(mm["duBefore"])) + \(ms(mm["duAfter"])), temp walk \(ms(mm["walk"]))" : ""
        lines.append("  \(joinTruthy(parts, ", "))\(m)")
      } else { lines.append("  disk and leftovers not recorded (older run)") }
      let left = r["leftProcs"].array
      if !left.isEmpty { lines.append("  left running at exit: \(procList(left, 10))") }
      if r["overdue"].truthy { lines.append("  marked overdue while running: far longer than its usual time, it may have been stuck in a loop") }
      if r["instantFail"].truthy { lines.append("  instant failure: failed within seconds, under 10% of its usual time; it probably never started (left out of estimates)") }
      return lines.joined(separator: "\n")
    }.joined(separator: "\n")
  }

  public static func typeSummary(_ type: String, _ list: [JSON], _ estimate: JSON, _ project: JSON = nil) -> JSON {
    let done = list.filter { $0["status"].asString == "done" }
    let ok = done.filter { $0["exitCode"] == 0 }
    let d = ok.map { $0["durationS"] }
    let nums = d.map { $0.jsNum }
    return [
      "type": .string(type), "project": project, "runs": .number(Double(list.count)), "failures": .number(Double(done.count - ok.count)),
      "instantFailures": .number(Double(list.filter { $0["instantFail"].truthy }.count)), "lost": .number(Double(list.count - done.count)),
      "medianS": Estimate.median(d), "minS": nums.isEmpty ? .null : .number(nums.min()!), "maxS": nums.isEmpty ? .null : .number(nums.max()!),
      "memMB": estimate["memMB"], "diskPeakMB": estimate["diskMB"],
      "leftMB": Estimate.median(done.map(leftBehind)), "estimate": estimate["basis"].isNull ? "unknown type" : estimate["basis"],
    ]
  }

  public static func ledgerText(_ data: [JSON]) -> String {
    if data.isEmpty { return "no finished runs yet" }
    let proj = { (d: JSON) in d["project"].isNull ? "?" : d["project"].jsText }
    let w = min(24, max(7, data.map { proj($0).jsLength }.max() ?? 7))
    let head = "type           \("project".padEnd(w)) runs failed lost  median   range              memory  disk peak  left  basis"
    return ([head] + data.map { d in
      [
        d["type"].jsText.padEnd(14), proj(d).jsSlice(0, w).padEnd(w), d["runs"].jsText.padStart(4), d["failures"].jsText.padStart(6), d["lost"].jsText.padStart(4),
        Format.span(d["medianS"]).padStart(7),
        (d["minS"].isNull ? "-" : "\(Format.span(d["minS"])) to \(Format.span(d["maxS"]))").padEnd(18), Format.size(d["memMB"]).padStart(7), Format.size(d["diskPeakMB"]).padStart(10),
        (d["leftMB"].isNull ? "-" : Format.size(d["leftMB"])).padStart(6), d["estimate"].jsText + (d["instantFailures"].truthy ? "; \(d["instantFailures"]) failed instantly" : ""),
      ].joined(separator: " ")
    }).joined(separator: "\n")
  }
}
