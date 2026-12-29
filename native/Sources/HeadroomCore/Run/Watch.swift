import Foundation

public struct Watchers {
  static let PANEL_MS = 4000.0
  static let TOGETHER_MS = 250.0

  public private(set) var who: [Int: Bool] = [:]
  var isLooking = false, at = Double.infinity, isAsked = false

  public init() {}

  public var isPanel: Bool { who.values.contains(true) }
  public var next: Double { isLooking || who.isEmpty ? .infinity : at }

  public mutating func watch(_ conn: Int, panel: Bool, _ now: Double) {
    let isMore = panel || who[conn] == nil
    who[conn] = panel
    if isMore { (at, isAsked) = (now, true) }
  }

  public mutating func leave(_ conn: Int) { who[conn] = nil }

  public mutating func changed(_ now: Double) { (at, isAsked) = (min(at, now + Watchers.TOGETHER_MS), true) }

  public mutating func begin(_ now: Double) -> Bool {
    if now < next || who.isEmpty { return false }
    (isLooking, isAsked, at) = (true, false, .infinity)
    return true
  }

  public mutating func end(_ began: Double, every ms: Double, _ now: Double) {
    isLooking = false
    at = min(isAsked ? at : .infinity, max(now, began + (isPanel ? Watchers.PANEL_MS : ms)))
  }
}

public final class Watch {
  static let TOP = 8
  static let HOUR: Double = 3600000
  static let KEPT_MS: Double = 60000
  static let KEPT_SAME_MS: Double = 600000

  public struct Learned {
    let reading: JSON, queue: JSON, at: Double
    var idle: Idle.Memory?, peaks: [JSON]?, subs: [JSON]?, tells: Idle.Tells?

    func save(_ db: Database) throws {
      try Store.keepReading(db, at, reading, queue)
      try idle?.save(db)
      if let peaks { try Recent.save(db, peaks, at) }
      if let subs { try Subwork.saveWork(db, subs, at) }
      if let tells { try Idle.say(db, tells) }
    }
  }

  struct Seen {
    var at = 0.0, depth = Scan.Depth.icon, result: JSON = .null, rows: [JSON] = []
    var agentProcs: [JSON] { result["readings"]["agentProcs"].array }
    var agents: (jobs: [JSON], list: [JSON]) = ([], [])
  }

  let db: Database, env: [String: String], settings: Settings, scan = Scan()
  var seen = Seen(), onsets = Onsets(), files = Sessions.Memory(), work = Subwork.Memory(), recent = Recent.Memory(), idle = Idle.Memory()
  var sessions: (at: Double, list: [JSON]) = (0, []), ledger: (stamp: JSON, day: Double, last: [JSON], today: JSON, left: [JSON]) = (.null, 0, [], .null, [])
  var detached: [JSON] = [], served: [Double: JSON] = [:]
  var past: [JSON] = [], limitOf: [String: Double] = [:], limitStamp = "", estimated: (key: String, v: JSON) = ("", .null), kept: (at: Double, stamp: JSON, v: JSON) = (0, .null, .null)
  var savedAt = 0.0, isLoaded = false

  var limits: JSON { settings.limits }
  var types: TypeSet { settings.types }

  public init(_ db: Database, env: [String: String] = Env.current) {
    self.db = db
    self.env = env
    settings = Settings(env)
  }

  func history(_ now: Double) throws -> [JSON] {
    past = past.filter { $0["at"].jsNum >= now - Watch.HOUR } + (try Store.history(db, max(now - Watch.HOUR, (past.last?["at"].jsNum ?? 0) + 1)))
    return past
  }

  func look(_ depth: Scan.Depth, _ mine: [JSON]?) throws -> [Change] {
    settings.refresh()
    if !isLoaded { (idle, isLoaded) = ((try? Idle.Memory(db)) ?? idle, true) }
    var (readings, errors) = try Store.fakeReading(env) ?? scan.take(depth)
    let t = nowMs(), q = limits["queue"]
    var pace = limits
    if depth == .panel { pace["queue"]["readingMaxAgeSeconds"] = .number(min(q["readingMaxAgeSeconds"].jsNum, Watchers.PANEL_MS / 1000)) }
    if readings["memory"].truthy, let m = try? Store.memoryFacts(db, readings["memory"], pace, t, onsets: onsets.read(db, t)) { readings["memory"] = m }
    let procs = readings["agentProcs"].asArray.map { idle.mark($0, t, limits) }
    if let procs { readings["agentProcs"] = .array(procs) }
    var result: JSON = ["at": .string(isoString(t)), "readings": readings]
    for (k, v) in Verdict.judge(readings, limits, history: try history(t), now: t).entries { result[k] = v }
    if !errors.keys.isEmpty { result["errors"] = errors }
    if t - (past.last?["at"].jsNum ?? 0) >= q["historyEverySeconds"].jsNum * 1000 {
      past.append(["at": .number(t), "memoryFree": readings["memory"]["freePercent"], "loadPerCore": readings["cpu"]["perCore"], "freeGB": readings["disk"]["freeGB"]])
    }
    try refreshLedger(t)
    let isFake = Env.get("HEADROOM_FAKE_READING", env) != nil
    seen = Seen(at: t, depth: isFake ? .panel : depth, result: result, rows: isFake || depth == .icon ? [] : scan.crowd.rows)
    var learned = Learned(reading: result, queue: q, at: t)
    if let procs {
      let isTime = t - savedAt >= q["historyEverySeconds"].jsNum * 1000
      let agentPids = Set(procs.filter { Procs.AGENTS[$0["name"].jsText] != nil }.map { $0["pid"].jsNum }), live = Set(procs.map { $0["pid"].jsNum })
      Idle.forget(except: live)
      _ = try? Sessions.pruneSessions(db.dir, { agentPids.contains($0) }, t, memory: files)
      let loaded = Sessions.loadSessions(db.dir, live: { live.contains($0) }, root: Sessions.projectsRoot(env), now: t, memory: files)
      files.forget()
      sessions = (t, loaded.map { Sessions.facts($0, t) })
      if isTime || depth == .panel, let rows = try? Subwork.collect(db, loaded, t, memory: work), isTime || !rows.isEmpty { learned.subs = rows }
      try? recent.refresh(db, t, stamp: ledger.stamp)
      let queue = try Book.queue(db, mine)
      served = try serving(queue["running"].array)
      let jobs = Watch.all(marked(queue))
      if depth != .icon && !isFake { detached = scan.crowd.detached(live.sorted(), jobs: jobs.filter { $0["state"].asString != "waiting" }, sids: Set(sessions.list.map { $0["sid"].jsText })) }
      seen.agents = (jobs, agents(jobs, recently: depth == .panel) { [self] f, now in recent.saw(Recent.running(f, now), t) })
      learned.peaks = recent.due(t, every: q["historyEverySeconds"].jsNum * 1000)
      let tells = try? Idle.left(db, Idle.TellCtx(rows: procs, sessions: { [self] in sessions.list }, agents: { [self] _ in seen.agents.list }, limits: limits, at: t, dir: db.dir))
      if let tells, !tells.isEmpty { learned.tells = tells }
      if isTime { (learned.idle, savedAt) = (idle, t) }
    }
    return [.learned(learned)]
  }

  func serving(_ running: [JSON]) throws -> [Double: JSON] {
    var out: [Double: JSON] = [:]
    for j in running where !j["ports"].truthy && !Servers.ends(j["type"].jsText) {
      guard let id = j["id"].asDouble, let child = j["childPid"].asDouble, served[id] != nil || (j["quietS"].asDouble ?? 0) >= limits["queue"]["stallSeconds"].jsNum,
            case let ports = Set(scan.crowd.family([child]).flatMap { Native.ports(pid_t($0)) }).sorted(), !ports.isEmpty else { continue }
      let e = served[id] != nil ? .null : Estimate.estimateOf(try Store.estimates(db, types, limits, for: [j], counted: false), j["type"].jsText, j["project"], key: j["key"].asString)
      if !Servers.isKnown(e, j["key"]) { out[id] = JSON(ports) }
    }
    return out
  }

  func marked(_ queue: JSON) -> JSON {
    if served.isEmpty { return queue }
    var out = queue
    out["running"] = .array(queue["running"].array.map { j in
      guard !j["ports"].truthy, let ports = served[j["id"].jsNum] else { return j }
      var x = j
      x["ports"] = ports
      return x
    })
    return out
  }

  func servers(_ st: JSON, _ agents: [JSON]) -> [JSON] { Servers.list(jobs: st["running"].array, agents: agents, detached: detached, now: st["now"].jsNum) }

  func left(_ now: Double) -> [JSON] {
    let serving = Set(detached.flatMap { $0["pids"].array.map(\.jsNum) })
    return Board.stillAlive(ledger.left, now).compactMap { l in
      var x = l
      x["procs"] = .array(l["procs"].array.filter { !serving.contains($0["pid"].jsNum) })
      return x["procs"].array.isEmpty ? nil : x
    }
  }

  func limit(_ name: String, _ project: JSON) -> Double {
    let stamp = settings.stamp + ledger.stamp.stringify()
    if limitStamp != stamp { (limitOf, limitStamp) = ([:], stamp) }
    let type = (Types.locate(name, types)?.type ?? types.other).name, key = "\(type)\0\(project.jsText)"
    if let hit = limitOf[key] { return hit }
    let e = (try? Store.estimates(db, types, limits, for: [["type": .string(type), "project": project]], counted: true)) ?? .null
    let v = Idle.idleLimit(name, project, estimates: e, types: types, queue: limits["queue"])
    limitOf[key] = v
    return v
  }

  func estimates(_ jobs: [JSON], counted: Bool = false) throws -> JSON {
    let key = settings.stamp + ledger.stamp.stringify() + Set(jobs.map { "\($0["type"])\0\($0["project"])\0\($0["key"])" }).sorted().joined(separator: "\n") + "\(counted)"
    if estimated.key != key { estimated = (key, try Store.estimates(db, types, limits, for: jobs, counted: counted)) }
    return estimated.v
  }

  func refreshLedger(_ now: Double) throws {
    let stamp = try Store.ledgerStamp(db), day = startOfLocalDay(now)
    if ledger.stamp == stamp && ledger.day == day { return }
    ledger = (stamp, day, try Watch.lastRuns(db), try Store.today(db, now), try Store.rows(db, "WHERE left_alive > 0 AND ended_at >= ?", [.string(isoString(now - 86400000))]))
  }

  static func all(_ queue: JSON) -> [JSON] { queue["waiting"].array + queue["running"].array + queue["finishing"].array }

  func agents(_ jobs: [JSON], recently: Bool, _ saw: (JSON, JSON) -> Void) -> [JSON] {
    withoutActuallyEscaping(saw) { saw in
      Procs.agents(seen.agentProcs, jobs, at: seen.at, sessions: sessions.list, recent: { [self] f, running in
        saw(f, running)
        return recently ? Recent.recentOf(f, running, recent.look) : .null
      }, idleLimit: limit)
    }
  }

  func agents(_ jobs: [JSON]) -> [JSON] { jobs == seen.agents.jobs ? seen.agents.list : agents(jobs, recently: seen.depth == .panel) { _, _ in } }

  func step(_ mine: [JSON]?, adjusted: Bool, extra: [JSON] = []) throws -> (st: JSON, all: [JSON]) {
    let now = nowMs(), r = seen.result
    try refreshLedger(now)
    var st = marked(try Book.queue(db, mine))
    st["now"] = .number(now)
    st["reading"] = r
    let waiting = st["waiting"].array, running = st["running"].array, all = Watch.all(st)
    var e = try estimates(all + extra, counted: adjusted)
    if adjusted { e = Estimate.adjust(e, Estimate.slowdown(r["readings"], cap: limits["queue"]["maxSlowdown"].jsNum)) }
    st["estimates"] = e
    st["decision"] = Admit.decide(waiting: waiting, running: running, reading: r["readings"], verdict: r["verdict"], estimates: e, limits: limits, now: now)
    return (st, all)
  }

  static func pick(_ v: JSON, _ keys: [String]) -> JSON { JSON(keys.map { ($0, v[$0]) }) }

  public func icon(_ mine: [JSON]?) throws -> JSON {
    let (st, all) = try step(mine, adjusted: false), q = limits["queue"], r = seen.result
    func commands(_ list: JSON) -> JSON { .array(list.array.map { Watch.pick($0, ["name", "ageS", "headroom", "loop", "server"]) }) }
    return [
      "at": r["at"], "now": st["now"], "limits": ["light": Watch.pick(limits["light"], ["diskFreeGB"]), "queue": Watch.pick(q, ["pollSeconds"])],
      "readings": Watch.pick(r["readings"], ["memory", "cpu", "disk", "battery"]),
      "headroom": Watch.queue(st, q),
      "agents": .array(agents(all).map { a in
        var x = Watch.pick(a, ["kind", "pid", "idle", "ended", "waiting", "idleLeft"])
        x["commands"] = commands(a["commands"])
        x["subagents"] = .array(a["subagents"].array.map { ["commands": commands($0["commands"])] })
        return x
      }),
    ]
  }

  static func queue(_ st: JSON, _ q: JSON) -> JSON {
    [
      "running": .array((st["running"].array + st["finishing"].array).map { j in
        var row = Board.runningRow(j, st, q)
        row["state"] = j["state"]
        return View.job(row)
      }),
      "waiting": .array(Board.waitingRows(st).map { View.waitRow($0, st["waiting"].array) }),
    ]
  }

  func holders(_ st: JSON, _ jobs: [JSON]) -> [JSON] { Holders.memoryHeld(st["decision"]) ? holders(jobs) : [] }

  func holders(_ jobs: [JSON]) -> [JSON] {
    Holders.memHolders(groups: seen.result["readings"]["processes"]["groups"]["memory"].array, rows: seen.agentProcs, jobs: jobs, sessions: seen.agentProcs.isEmpty ? [] : sessions.list)
  }

  func keep(_ now: Double) {
    guard now - kept.at >= Watch.KEPT_MS, let stamp = try? Store.ledgerStamp(db), stamp != kept.stamp || now - kept.at >= Watch.KEPT_SAME_MS else { return }
    kept = (now, stamp, (try? View.keptSummary(db, limits, env: env)) ?? .null)
  }

  public func panel(_ mine: [JSON]?) throws -> JSON {
    let (st, all) = try step(mine, adjusted: false), now = st["now"].jsNum, r = seen.result, q = limits["queue"]
    let p = r["readings"]["processes"], lo = r["readings"]["leftovers"], h = try history(now)
    let list = agents(all)
    var headroom = Watch.queue(st, q)
    headroom["servers"] = .array(servers(st, list))
    headroom["holders"] = .array(holders(st, all))
    headroom["leftBehind"] = .array(left(now).map { l in
      [
        "id": l["id"], "type": l["type"], "label": l["label"], "project": l["project"], "session": View.sid(l["session"]), "endedAt": l["endedAt"],
        "procs": .array(l["procs"].array.map { ["name": View.base($0["name"]), "pid": $0["pid"]] }),
      ]
    })
    headroom["timesScaled"] = 1
    return [
      "at": r["at"],
      "now": .number(now),
      "verdict": r["verdict"],
      "reasons": r["reasons"],
      "limits": ["stop": limits["stop"], "light": limits["light"], "queue": Watch.pick(q, ["pollSeconds", "overdueFactor", "overdueMinSeconds", "tmpKeepHours"])],
      "readings": Watch.pick(r["readings"], ["memory", "cpu", "disk", "battery", "thermal", "network", "gpu"]),
      "errors": r["errors"].or(.emptyObject),
      "notes": .array(try Notes.active(db, everything: true, now: now).map { Notes.noteJson($0, now) }),
      "headroom": headroom,
      "processes": [
        "byMemory": .array(p["groups"]["memory"].array.prefix(Watch.TOP).map(View.procRow)),
        "byCpu": .array(p["groups"]["cpu"].array.prefix(Watch.TOP).map(View.procRow)),
        "apps": p["apps"].isArray ? p["apps"] : .null,
        "byNet": p["byNet"].isArray ? .array(p["byNet"].array.map { ["name": View.base($0["name"]), "count": $0["count"], "inBps": $0["inBps"], "outBps": $0["outBps"]] }) : .null,
        "leftovers": lo.truthy ? [
          "spinningCount": lo["spinningCount"], "cores": lo["cores"], "loopCount": lo["loopCount"], "oldestS": lo["oldestS"],
          "longLived": .array(lo["longLived"].array.map { ["name": View.base($0["name"]), "ageS": $0["ageS"], "mb": $0["mb"]] }),
        ] : .null,
      ],
      "agents": .array(Subwork.attachNotes(list, work.note)),
      "last": .array(ledger.last),
      "today": ledger.today,
      "history": Watch.columns(h, ["at", "memoryFree", "loadPerCore", "freeGB"]),
      "kept": kept.v,
    ]
  }

  static func columns(_ rows: [JSON], _ keys: [String]) -> JSON { JSON(keys.map { k in (k, .array(rows.map { $0[k] })) }) }

  static func lastRuns(_ db: Database) throws -> [JSON] {
    try Store.rows(db, "", [], TOP).map { r in
      [
        "id": r["id"], "type": r["type"], "label": r["label"], "project": r["project"], "endedAt": r["endedAt"], "status": r["status"], "exitCode": r["exitCode"],
        "signal": r["signal"], "stoppedBy": r["stoppedBy"], "forced": r["forced"], "overdue": r["overdue"], "tookS": r["durationS"],
        "usualS": r["estMinutes"].isNull ? .null : .number(jsRound(r["estMinutes"].jsNum * 60)),
        "usualIsGuess": .bool(!r["estBasis"].truthy || r["estBasis"].jsText.hasPrefix("guess")), "peakMB": r["peakMB"], "leftMB": Report.leftBehind(r),
        "instantFail": r["instantFail"],
      ]
    }
  }

  public func see(panel: Bool, _ mine: [JSON]) throws -> (icon: JSON, panel: JSON?, changes: [Change]) {
    if panel && Env.get("HEADROOM_FAKE_READING", env) == nil { scan.prime() }
    if panel { keep(nowMs()) }
    let changes = try look(panel ? .panel : .icon, mine)
    return (try icon(mine), panel ? try self.panel(mine) : nil, changes)
  }

  var quick: (Double, JSON) { (seen.at, short) }

  var short: JSON {
    var r = seen.result
    for k in ["processes", "leftovers", "agentProcs"] { r["readings"].remove(k) }
    return r
  }

  public func answer(_ ask: JSON, _ mine: [JSON]?) throws -> (v: JSON, changes: [Change]) {
    var changes: [Change] = []
    func young(_ depth: Scan.Depth, within ms: Double) throws {
      if nowMs() - seen.at < ms && seen.depth.rawValue >= depth.rawValue { return }
      changes = try look(depth, mine)
    }
    let maxAge = limits["queue"]["readingMaxAgeSeconds"].jsNum * 1000
    switch ask["want"].asString {
    case "status":
      try young(.status, within: 0)
      var r = seen.result, st = try Book.queue(db, mine)
      r["readings"].remove("agentProcs")
      st = ["running": JSON(st["running"].array.count), "waiting": JSON(st["waiting"].array.count)]
      r["headroom"] = st
      return (r, changes)
    case "reading":
      try young(.status, within: maxAge)
      return (short, changes)
    case "board":
      try young(.status, within: maxAge)
      let (st, all) = try step(mine, adjusted: true), now = st["now"].jsNum
      var b = Board.boardData(st, holders: holders(st, st["waiting"].array + st["running"].array), left: left(now), limits), list = agents(all)
      b["servers"] = .array(servers(st, list))
      b["sessions"] = .array(Board.sessionRows(list))
      b["notes"] = .array(try Notes.active(db, everything: true, now: now))
      b["now"] = st["now"]
      return (b, changes)
    case "room":
      try young(.status, within: maxAge)
      var (st, _) = try step(mine, adjusted: true, extra: (types.list + [types.other]).map { ["type": .string($0.name), "project": ask["project"]] })
      st["reading"] = short
      return (st, changes)
    case "holders":
      try young(.status, within: maxAge)
      return (["holders": .array(holders(ask["jobs"].array))], changes)
    case "panel":
      try young(.panel, within: Watchers.PANEL_MS)
      keep(nowMs())
      return (try panel(mine), changes)
    case "app":
      try young(.status, within: maxAge)
      if seen.rows.isEmpty { scan.crowd.look(whole: true) }
      return (Apps.tree(seen.rows.isEmpty ? scan.crowd.rows : seen.rows, scan.crowd.watts, key: ask["key"].jsText, owner: scan.crowd.owner) ?? .null, changes)
    case "subagent": return (try Subwork.subwork(db, ask["id"]), changes)
    default: throw JSONError(message: "unknown question")
    }
  }
}
