import CryptoKit
import Foundation

public enum Hook {
  public static var HEADROOM: String { joinPath(Paths.ROOT, "headroom.mjs") }
  public static var HOOKS: String { joinPath(Paths.ROOT, "hooks") }
  public static let PLUGIN_HOOKS = "${CLAUDE_PLUGIN_ROOT}/hooks"
  public static let WAKE_TIMEOUT: Double = 600

  public static func stuckText(_ n: JSON) -> String {
    let disk = n["resource"].asString == "disk"
    return "stuck: needs \(Format.gb(n["needMB"]))\(disk ? " disk" : ""), \(disk ? "free above the floor" : "room") \(Format.gb(n["afterMB"])) even after Headroom jobs end"
  }

  public static func usual(_ e: JSON) -> String { "\(Estimate.forecast(e)) and \(Format.size(e["memMB"])); estimate: \(e["basis"])" }

  public static let HOOK_KEYWORDS = ["npm", "yarn", "bun ", "--test", "test.mjs", "cargo", "tauri", "bench", "xcodebuild", "swift ", "docker", "playwright", "cypress",
                                     "vite", "jest", "mocha", "pytest", "go test", "deno test", "gradle", "mvn", "next build"]

  static let binCallRe = re("(?:^|[\\s/\"'])headroom[\"']?\\s+(?:run|status|check|board|room|ledger|last|plan|residue|shadow|procs|note|notes|view|hook|install|uninstall|reading)(?=\\s|$)")

  public static func callsHeadroom(_ command: String) -> Bool { command.contains("headroom") && (command.contains("headroom.mjs") || binCallRe.test(command)) }

  public static func hookSees(_ command: String) -> Bool { !callsHeadroom(command) && HOOK_KEYWORDS.contains { command.contains($0) } }

  public static func liveCpu() -> JSON {
    var l = [Double](repeating: 0, count: 3)
    _ = getloadavg(&l, 3)
    return ["cpu": ["cores": .number(Double(ProcessInfo.processInfo.processorCount)), "load": JSON(l)]]
  }

  static let cdRe = re("(?:^|&&|;|\\(|\\|\\|)\\s*cd\\s+(?:\"([^\"]*)\"|'([^']*)'|([^\\s;&|)]+))", "g")
  static let homeLike = re("^[~$-]")

  static func resolve(_ dir: String, _ to: String) -> String {
    URL(fileURLWithPath: to, relativeTo: URL(fileURLWithPath: dir, isDirectory: true)).standardizedFileURL.path
  }

  public static func projectOf(_ cwd: String, _ prefix: String = "") -> String { basename(dirOf(cwd, prefix)) }

  public static func dirOf(_ cwd: String, _ prefix: String = "") -> String {
    var dir = cwd
    for m in cdRe.matchAll(prefix) {
      if let to = m[1] ?? m[2] ?? m[3], !to.isEmpty, !homeLike.test(to) { dir = resolve(dir, to) }
    }
    return URL(fileURLWithPath: dir).resolvingSymlinksInPath().path
  }

  public static func key(_ dir: String, _ exact: String?) -> String? {
    guard let exact else { return nil }
    return SHA256.hash(data: Data((dir + "\n" + exact).utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
  }

  public static func seenKey(_ command: String, _ cwd: String, _ hit: Located?) -> String? {
    guard let hit else { return key(dirOf(cwd, command), Types.exact(command)) }
    if let w = wrapped(command, hit) { return key(dirOf(cwd, command), Types.exact(w.body)) }
    let at = max(0, hit.at)
    let words = Types.segments(hit.text).first.map { Types.words($0, 0) } ?? []
    let first = Types.exact(words: words).map { (Types.settings(Types.before(command, at)) + [$0]).joined(separator: " ") }
    return key(dirOf(cwd, command.jsSlice(0, at)), first)
  }

  static let sidRe = re("^[\\w-]+$")

  public static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

  public static func wrapped(_ command: String, _ hit: Located) -> (head: String, body: String)? {
    if !hit.nested && hit.hits == 1 { return nil }
    var from = 0
    for s in Types.parse(command) {
      if s.parent != nil || s.toks[0].text != "cd" || s.sep != "&&" { break }
      from = s.next
    }
    return (command.jsSlice(0, from).jsTrim, command.jsSlice(from).jsTrim)
  }

  static let typeNameRe = re("^[\\w.-]+$")

  public static func redirect(_ command: String, _ hit: Located, _ session: JSON) -> String {
    let sid = session.isString && sidRe.test(session.jsText) ? " --session \(session.jsText)" : ""
    let run = "\"\(Paths.SELF)\" run\(sid)"
    guard let w = wrapped(command, hit) else { return "\(command.jsSlice(0, hit.at))\(run)\(envFlags(Types.before(command, hit.at).keys.sorted())) -- \(command.jsSlice(hit.at))".jsTrim }
    let type = typeNameRe.test(hit.type.name) ? " --type \(hit.type.name)" : ""
    return "\(w.head.isEmpty ? "" : "\(w.head) ")\(run)\(type) -- sh -c \(quote(w.body))"
  }

  static func envFlags(_ names: [String]) -> String { names.map { " --env \($0)" }.joined() }

  static let envRe = re("--env\\s+([A-Za-z_]\\w*)", "g")
  static let dashes = re("\\s--\\s")

  static func missingEnv(_ command: String, _ run: Located) -> (names: [String], fixed: String)? {
    let tail = command.jsSlice(run.at)
    guard let end = dashes.exec(tail) else { return nil }
    let given = Set(envRe.matchAll(tail.jsSlice(0, end.index)).compactMap { $0[1] })
    let names = Types.before(command, run.at).keys.filter { !given.contains($0) }.sorted()
    if names.isEmpty { return nil }
    let cut = run.at + end.index
    return (names, "\(command.jsSlice(0, cut))\(envFlags(names))\(command.jsSlice(cut))")
  }

  static let UNIT: [String: Double] = ["": 1, "s": 1, "m": 60, "h": 3600, "d": 86400]
  static let timeoutRe = re("(?:^|&&|;|\\|\\||\\(|\\bnice(?: -n \\S+)?)\\s*(?:\\S+=\\S+\\s+)*g?timeout(?:\\s+-\\S+(?:\\s+\\d+[smhd]?)?)*\\s+(\\d+(?:\\.\\d+)?)([smhd]?)(?=\\s)")

  public static func innerTimeout(_ command: JSON) -> Double? {
    guard let c = command.asString, c.contains("timeout"), let m = timeoutRe.exec(c) else { return nil }
    return JSON.string(m[1]!).jsNum * (UNIT[m[2] ?? ""] ?? 1)
  }

  static func toolTimeout(_ event: JSON, _ env: [String: String]) -> Double? {
    let t = event["tool_input"]
    if t["run_in_background"] == .bool(true) { return nil }
    if let ms = t["timeout"].asDouble, ms > 0 { return ms / 1000 }
    guard let file = event["transcript_path"].asString, file.hasPrefix(Sessions.projectsRoot(env) + "/") else { return nil }
    let d = env["BASH_DEFAULT_TIMEOUT_MS"].map { JSON.string($0).jsNum } ?? .nan
    return (d > 0 ? d : 120000) / 1000
  }

  public static func timeoutOf(_ event: JSON, _ env: [String: String] = Env.current) -> Double? {
    [toolTimeout(event, env), innerTimeout(event["tool_input"]["command"])].compactMap { $0 }.min()
  }

  public static func cutoffLine(_ e: JSON, _ timeoutS: Double?) -> String? {
    guard let timeoutS, e["source"].asString == "measured" else { return nil }
    let usual = e["usualMinutes"].or(e["minutes"]).jsNum * 60, f = e["factor"].or(1).jsNum, at = usual * f
    if !(at > timeoutS) { return nil }
    return "headroom: usually \(Format.span(usual))\(f > 1 ? ", about \(Format.span(at)) at current load" : ""); your timeout is \(Format.span(timeoutS)): use run_in_background or a longer timeout"
  }

  static let runRe = re("headroom(?:\\.mjs)?[\"']?\\s+run((?:\\s+(?!--\\s)\\S+)*?)\\s+--\\s+([\\s\\S]+)$")
  static let typeFlagRe = re("--type\\s+(\\S+)")

  public static func headroomRunOf(_ command: String, _ types: TypeSet) -> Located? {
    guard let m = runRe.exec(command) else { return nil }
    let named = typeFlagRe.exec(m[1] ?? "")?[1]
    let type: JobType? = named.map { types.named($0) } ?? (Types.locate(m[2], types)?.type ?? types.other)
    guard let type else { return nil }
    return Located(type: type, at: m.index, text: m[2] ?? "")
  }

  public static func context(_ lines: [String]) -> JSON? {
    lines.isEmpty ? nil : ["hookSpecificOutput": ["hookEventName": "PreToolUse", "additionalContext": .string(lines.joined(separator: "\n"))]]
  }

  static func undef(_ v: JSON) -> String { v.isNull ? "undefined" : v.jsText }

  public static func answer(_ input: String, _ limits: JSON, _ types: TypeSet, tell: [String] = [], env: [String: String] = Env.current) throws -> JSON? {
    let event = try JSON.parse(input)
    guard let command = event["tool_input"]["command"].asString else { return context(tell) }
    let isHeadroom = callsHeadroom(command)
    let run = isHeadroom ? headroomRunOf(command, types) : nil
    if isHeadroom { rememberRun(event, command, env) }
    if let run, let m = missingEnv(command, run) {
      let reason = "Headroom: name the variables set in front of this run, so its times are kept apart from other settings. Run exactly this instead: \(m.fixed)"
      return ["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": .string(reason)]]
    }
    guard let hit = run ?? (isHeadroom ? nil : Types.locate(command, types)) else { return context(tell) }
    let timeout = timeoutOf(event, env)
    if run != nil && timeout == nil { return context(tell) }
    let db = try Store.open(Paths.stateDir(env), busyMs: 2000)
    defer { db.close() }
    let q = try Store.queue(db)
    let waiting = q["waiting"].array, running = q["running"].array, quiet = run != nil || (!hit.type.heavy && waiting.isEmpty && running.isEmpty)
    if quiet && timeout == nil { return context(tell) }
    let now = nowMs()
    let cwd = event["cwd"].asString.flatMap { $0.isEmpty ? nil : $0 } ?? FileManager.default.currentDirectoryPath
    let project = projectOf(cwd, command.jsSlice(0, max(0, hit.at)))
    let cmdKey = seenKey(command, cwd, hit)
    let me: JSON = ["id": -1, "type": .string(hit.type.name), "heavy": .bool(hit.type.heavy), "project": .string(project), "priority": 0, "arrivedAt": .number(now), "key": JSON(cmdKey)]
    let estimates = try Store.estimates(db, types, limits, for: [me] + (quiet ? [] : waiting + running), counted: false)
    let e = Store.withCommand(Estimate.estimateOf(estimates, hit.type.name, .string(project), key: cmdKey), Store.commandId(db, cmdKey))
    let cutoff = cutoffLine(e, timeout)
    if quiet { return context(tell + [cutoff].compactMap { $0 }) }
    let r = try Store.latestRoom(db)
    let fresh = r.truthy && now - (parseISO(r["at"].jsText) ?? .nan) < 120000
    var freeGB: Double? = fresh ? r["readings"]["disk"]["freeGB"].asDouble : nil
    if freeGB == nil { freeGB = Read.readDisk()?["freeGB"].asDouble }
    let d = Report.diskEffect(freeGB, e["diskMB"].asDouble, limits)
    let all = waiting + [me]
    let decision = Admit.decide(waiting: all, running: running, reading: r["readings"], verdict: r["verdict"], estimates: estimates, limits: limits, now: now)
    var wait = !waiting.isEmpty || !running.isEmpty ? "unknown" : "none from other jobs"
    if fresh {
      let w = Admit.expectedWait(me, waiting: all, running: running, estimates: estimates, decision: decision, now: now)
      let n = decision["need"]["-1"]
      let blocked = decision["blocked"]["-1"].asString
      wait = w == 0 ? "none, it would start now"
        : blocked == "stuck" && n.truthy ? stuckText(n)
        : w == nil ? "unknown (\(blocked == "mac" ? "held by the Mac's state: " : "")\(undef(decision["because"]["-1"])))"
        : "about \(Format.span(w))"
    }
    let standing = decision["running"]
    let busy = running.map { Format.who($0, Admit.standingText(standing[$0["id"].jsText])) }.joined(separator: ", ")
    let queued = waiting.isEmpty ? "" : " (\(waiting.prefix(3).map { Format.who($0) }.joined(separator: ", "))\(waiting.count > 3 ? " and more" : ""))"
    var notes: [String] = [], instant: [JSON] = []
    do {
      let all = try Notes.active(db, project: .string(project), notSession: event["session_id"].isString ? event["session_id"] : .null, now: now)
      notes = Notes.noteLines(all, all.count > 2 ? 1 : 2, now)
      instant = try Store.instantFails(db, .string(project), now - limits["queue"]["instantFailWindowMinutes"].jsNum * 60000)
    } catch {}
    let head = hit.type.heavy
      ? "Headroom: this is a heavy \(hit.type.name) command (\(usual(e))); agents on this Mac take turns for heavy work."
      : "Headroom: other jobs are running or queued on this Mac, so this \(hit.type.name) command (\(usual(e))) takes its turn too."
    var lines: [String?] = [
      head,
      "Run exactly this instead (keep any cd ... && in front, as shown): \(redirect(command, hit, event["session_id"]))",
      "Other Headroom jobs now running: \(busy.isEmpty ? "nothing" : busy); \(waiting.count) waiting\(queued); estimated wait \(wait)\(fresh ? "" : " (no recent reading)").",
      d["crosses"].truthy ? "Disk (the Mac's state): \(d["nowGB"]) GB free now, about \(d["atPeakGB"]) GB at its peak (\(Format.size(e["diskMB"]))), under the \(d["limitGB"]) GB \(d["crosses"]) limit." : nil,
      instant.count >= 2 ? "\(Report.instantHereText(JSON(instant.count), limits["queue"]["instantFailWindowMinutes"]))." : nil,
    ]
    lines += notes.map { $0 }
    lines.append(cutoff)
    lines += tell.map { $0 }
    lines += [
      "If the wait plus \(Format.span(e["minutes"].jsNum * 60)) could exceed your command timeout, start it as a background command and check on it later.",
      "Headroom never stops or kills your commands; if your own command timeout hits, the run is stopped with it and recorded (headroom last).",
      "You decide: add --force after \"run\" to start now regardless (not possible while the Mac says stop).",
    ]
    let reason = lines.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    let key = wrapped(command, hit).map { Hints.keyOf(["sh", "-c", $0.body]) } ?? Hints.commandKey(command, hit.at)
    _ = try? Hints.saveHint(db, session: event["session_id"], key: JSON(key), description: event["tool_input"]["description"], now: now)
    return ["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": .string(reason)]]
  }

  static func rememberRun(_ event: JSON, _ command: String, _ env: [String: String]) {
    guard event["tool_input"]["description"].isString, event["session_id"].isString, let key = Hints.headroomRunKey(command) else { return }
    guard let db = try? Store.open(Paths.stateDir(env), busyMs: 200) else { return }
    defer { db.close() }
    _ = try? Hints.saveHint(db, session: event["session_id"], key: .string(key), description: event["tool_input"]["description"])
  }

  static let EVENTS: [String: [String]] = [
    "claude": ["PostToolUse", "PostToolUseFailure", "SubagentStart", "SubagentStop", "Notification", "SessionEnd"],
    "codex": ["PostToolUse", "SubagentStart", "SubagentStop", "SessionEnd"],
  ]

  public static func hookConfig(_ dir: String = HOOKS, _ agent: String = "claude") -> JSON {
    func cmd(_ shell: String, _ f: String) -> JSON { .string("\(shell) \"\(dir)/\(f)\"") }
    let event: JSON = ["hooks": [["type": "command", "command": cmd("bash", "event.sh"), "timeout": 5, "async": true]]]
    var hooks: JSON = [
      "SessionStart": [["hooks": [["type": "command", "command": cmd("sh", "session-start.sh"), "timeout": 5]]]],
      "PreToolUse": [["matcher": .string(agent == "codex" ? "^Bash$" : "Bash"), "hooks": [["type": "command", "command": cmd("sh", "pretool.sh"), "timeout": 20]]]],
    ]
    for e in EVENTS[agent] ?? [] { hooks[e] = [event] }
    hooks["UserPromptSubmit"] = [["hooks": [["type": "command", "command": cmd("bash", "tell.sh"), "timeout": 5]]]]
    if agent == "claude" { hooks["Stop"] = [["hooks": [["type": "command", "command": .string("\(cmd("bash", "tell.sh").jsText) \(jsNumber(WAKE_TIMEOUT))"), "timeout": .number(WAKE_TIMEOUT), "asyncRewake": true]]]] }
    return ["hooks": hooks]
  }

  public static func mergeHooks(_ current: JSON, _ add: JSON, _ dir: String = HOOKS) -> JSON {
    func ours(_ g: JSON) -> Bool { g["hooks"].array.contains { ($0["command"].asString ?? "").contains("\"\(dir)/") } && g["hooks"].isArray }
    var hooks = JSON.emptyObject
    for (event, groups) in current["hooks"].entries {
      let kept: JSON = groups.isArray ? .array(groups.array.filter { !ours($0) }) : groups
      if !kept.isArray || !kept.array.isEmpty { hooks[event] = kept }
    }
    for (event, groups) in add["hooks"].entries { hooks[event] = .array(hooks[event].array + groups.array) }
    var out = current.isObject ? current : .emptyObject
    out["hooks"] = hooks
    return out
  }

  public static func installText() -> String {
    [
      "Add to ~/.claude/settings.json (merge into an existing \"hooks\" object if there is one):",
      hookConfig(HOOKS, "claude").stringify(2),
      "",
      "Content for ~/.codex/hooks.json:",
      hookConfig(HOOKS, "codex").stringify(2),
      "",
      "Headroom wrote nothing. Install these yourself.",
    ].joined(separator: "\n")
  }
}
