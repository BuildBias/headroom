import Foundation

public enum Run {
  public static let SIGNALS: [(String, Int32)] = [("SIGINT", SIGINT), ("SIGTERM", SIGTERM), ("SIGHUP", SIGHUP)]

  static let SIGNAL_NAMES: [Int32: String] = [
    1: "SIGHUP", 2: "SIGINT", 3: "SIGQUIT", 4: "SIGILL", 5: "SIGTRAP", 6: "SIGABRT", 7: "SIGEMT", 8: "SIGFPE", 9: "SIGKILL", 10: "SIGBUS",
    11: "SIGSEGV", 12: "SIGSYS", 13: "SIGPIPE", 14: "SIGALRM", 15: "SIGTERM", 16: "SIGURG", 17: "SIGSTOP", 18: "SIGTSTP", 19: "SIGCONT",
    20: "SIGCHLD", 21: "SIGTTIN", 22: "SIGTTOU", 23: "SIGIO", 24: "SIGXCPU", 25: "SIGXFSZ", 26: "SIGVTALRM", 27: "SIGPROF", 28: "SIGWINCH",
    29: "SIGINFO", 30: "SIGUSR1", 31: "SIGUSR2",
  ]

  static let ERRNO_NAMES: [Int32: String] = [
    EPERM: "EPERM", ENOENT: "ENOENT", E2BIG: "E2BIG", ENOEXEC: "ENOEXEC", ENOMEM: "ENOMEM", EACCES: "EACCES", EEXIST: "EEXIST",
    ENOTDIR: "ENOTDIR", EISDIR: "EISDIR", ETXTBSY: "ETXTBSY", ELOOP: "ELOOP", ENAMETOOLONG: "ENAMETOOLONG", EAGAIN: "EAGAIN",
    ENOSPC: "ENOSPC", EROFS: "EROFS", EBUSY: "EBUSY", EINVAL: "EINVAL", EMFILE: "EMFILE", ENOTEMPTY: "ENOTEMPTY", EIO: "EIO",
  ]

  public static func errnoName(_ e: Int32) -> String { ERRNO_NAMES[e] ?? "E\(e)" }

  public static func errnoText(_ e: Int32) -> String {
    let s = String(cString: strerror(e))
    return s.prefix(1).lowercased() + s.dropFirst()
  }

  public struct SysError: Error, CustomStringConvertible {
    public let code: Int32
    public let message: String
    public var description: String { message }
  }

  static func posixCode(_ e: Error) -> Int32? {
    if let s = e as? SysError { return s.code }
    let n = e as NSError
    if n.domain == NSPOSIXErrorDomain { return Int32(n.code) }
    if let u = n.userInfo[NSUnderlyingErrorKey] as? NSError, u.domain == NSPOSIXErrorDomain { return Int32(u.code) }
    return nil
  }

  static func codeOf(_ e: Error) -> String? { posixCode(e).map(errnoName) }

  static func brief(_ e: Error) -> String { "\(e)".components(separatedBy: "\n")[0].jsSlice(0, 160) }

  static func warn(_ line: String) { stderrWrite(line + "\n") }

  public static func parseTime(_ t: String) -> Double {
    var d = "0", rest = t
    if t.contains("-") {
      let parts = t.components(separatedBy: "-")
      d = parts[0]
      rest = parts.count > 1 ? parts[1] : ""
    }
    let total = rest.components(separatedBy: ":").reversed().enumerated().reduce(0.0) { s, iv in s + JSON.string(iv.element).jsNum * pow(60, Double(iv.offset)) }
    return JSON.string(d).jsNum * 86400 + total
  }

  public struct PsRow {
    public var pid: Double
    public var ppid: Double
    public var pgid: Double
    public var rss: Double
    public var cpu: Double
    public var start: Double?
    public var name: String
    public init(pid: Double, ppid: Double, pgid: Double = .nan, rss: Double = 0, cpu: Double = 0, start: Double? = nil, name: String = "?") {
      self.pid = pid
      self.ppid = ppid
      self.pgid = pgid
      self.rss = rss
      self.cpu = cpu
      self.start = start
      self.name = name
    }
  }

  public final class PidMap<V> {
    public private(set) var keys: [Double] = []
    var vals: [Double: V] = [:]
    public init() {}
    public init(_ pairs: [(Double, V)]) { for (k, v) in pairs { set(k, v) } }
    public subscript(_ k: Double) -> V? { vals[k] }
    public func has(_ k: Double) -> Bool { vals[k] != nil }
    public func set(_ k: Double, _ v: V) {
      if vals[k] == nil { keys.append(k) }
      vals[k] = v
    }
    public func delete(_ k: Double) { if vals.removeValue(forKey: k) != nil { keys.removeAll { $0 == k } } }
    public var count: Int { keys.count }
    public var values: [V] { keys.map { vals[$0]! } }
  }

  public final class Members {
    public let map: PidMap<Double?>
    public let prune: Bool
    public init() { map = PidMap(); prune = true }
    public init(set pids: [Double]) { map = PidMap(pids.map { ($0, nil) }); prune = false }
    public var keys: [Double] { map.keys }
  }

  static let wsRe = re("\\s+")
  static let digitsRe = re("^\\d+$")

  public static func psRows(_ psText: String?, _ now: Double = nowMs()) -> [PsRow] {
    let lines = (psText ?? "").components(separatedBy: "\n")
    let head = lines.first ?? ""
    let cols = wsRe.split(head.jsTrim)
    let fixed = cols.last == "COMM" ? cols.count - 1 : cols.count
    return lines.dropFirst().map { wsRe.split($0.jsTrim) }.filter { $0.count >= fixed && digitsRe.test($0[0]) }.map { r in
      var v: [String: String] = [:]
      for (i, c) in cols.prefix(fixed).enumerated() { v[c] = r[i] }
      let comm = Array(r[fixed...])
      func num(_ k: String) -> Double { v[k].map { JSON.string($0).jsNum } ?? .nan }
      return PsRow(pid: num("PID"), ppid: num("PPID"), pgid: num("PGID"), rss: num("RSS"), cpu: parseTime(v["TIME"] ?? "0:00"),
                   start: v["ELAPSED"].map { now - parseTime($0) * 1000 }, name: comm.isEmpty ? "?" : basename(comm.joined(separator: " ")))
    }
  }

  static func known(_ rows: [PsRow], _ members: Members) -> [Double] {
    var byPid: [Double: PsRow] = [:]
    for r in rows { byPid[r.pid] = r }
    var out: [Double] = []
    for pid in members.keys {
      let start = members.map[pid] ?? nil
      if let r = byPid[pid], start == nil || r.start == nil || abs(r.start! - start!) < 3000 { out.append(pid) }
      else if members.prune { members.map.delete(pid) }
    }
    return out
  }

  public static func tree(_ rows: [PsRow], _ root: Double?, _ members: Members = Members()) -> Set<Double> {
    let present = Set(rows.map(\.pid))
    var kids: [Double: [Double]] = [:]
    for r in rows { kids[r.ppid, default: []].append(r.pid) }
    var out = Set<Double>()
    var todo = ([root].compactMap { $0 } + known(rows, members)).filter { present.contains($0) }
    let me = Double(getpid())
    while let p = todo.popLast() {
      if out.contains(p) || p <= 1 || p == me { continue }
      out.insert(p)
      todo.append(contentsOf: kids[p] ?? [])
    }
    return out
  }

  public static func stillAlive(_ rows: [PsRow], _ root: Double?, _ members: Members = Members()) -> [JSON] {
    let t = tree(rows, root, members)
    return rows.filter { $0.pid != root && t.contains($0.pid) }.map { ["pid": .number($0.pid), "name": .string($0.name)] }
  }

  public static func stillAlive(_ psText: String, _ root: Double?, _ members: Members = Members()) -> [JSON] {
    stillAlive(psRows(psText), root, members)
  }

  public static func treeUsage(_ rows: [PsRow], _ root: Double?, _ seen: PidMap<Double>, _ members: Members) -> (rssMB: Double, cpuS: Double) {
    let u = treeUsage(rows, root, seen, members, foot: { _ in nil })
    return (u.rssMB, u.cpuS)
  }

  public static func treeUsage(_ rows: [PsRow], _ root: Double?, _ seen: PidMap<Double>, _ members: Members, foot: (Double) -> Double?) -> (rssMB: Double, cpuS: Double, footMB: Double) {
    let t = tree(rows, root, members)
    var rss = 0.0, kept = 0.0
    for r in rows where t.contains(r.pid) {
      rss += r.rss
      kept += foot(r.pid).map { $0 / 1024 } ?? r.rss
      if !members.map.has(r.pid) { members.map.set(r.pid, r.start) }
      seen.set(r.pid, Swift.max(seen[r.pid] ?? 0, r.cpu))
    }
    return (jsRound(rss / 1024), jsRound(seen.values.reduce(0, +) * 100) / 100, jsRound(kept / 1024))
  }

  public static func treeUsage(_ psText: String, _ root: Double?, _ seen: PidMap<Double> = PidMap(), _ members: Members = Members(), _ now: Double = nowMs()) -> JSON {
    let u = treeUsage(psRows(psText, now), root, seen, members)
    return ["rssMB": .number(u.rssMB), "cpuS": .number(u.cpuS)]
  }

  static func nameOf(_ pid: pid_t, _ bsd: proc_bsdinfo) -> String {
    var path = [CChar](repeating: 0, count: Int(4 * MAXPATHLEN))
    if proc_pidpath(pid, &path, UInt32(path.count)) > 0 {
      let n = basename(String(cString: path))
      if !n.isEmpty { return n }
    }
    let n = Native.cString(bsd.pbi_comm)
    return n.isEmpty ? "?" : n
  }

  public static func liveRows(names: Bool = false) -> [PsRow]? {
    let n = proc_listallpids(nil, 0)
    if n <= 0 { return psText().map { psRows($0) } }
    var pids = [pid_t](repeating: 0, count: Int(n) + 64)
    let got = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    if got <= 0 { return psText().map { psRows($0) } }
    var out: [PsRow] = []
    var bsd = proc_bsdinfo(), task = proc_taskinfo()
    let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.size), taskSize = Int32(MemoryLayout<proc_taskinfo>.size)
    for pid in pids.prefix(Int(got)) where pid > 0 {
      guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize else { continue }
      var row = PsRow(pid: Double(pid), ppid: Double(bsd.pbi_ppid), pgid: Double(bsd.pbi_pgid),
                      start: Double(bsd.pbi_start_tvsec) * 1000 + Double(bsd.pbi_start_tvusec) / 1000)
      if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, taskSize) == taskSize {
        row.rss = Double(task.pti_resident_size / 1024)
        row.cpu = Double(task.pti_total_user + task.pti_total_system) * Native.timebase / 1e9
      }
      if names { row.name = nameOf(pid, bsd) }
      out.append(row)
    }
    return out
  }

  static func psText() -> String? {
    let r = Native.run("/bin/ps", ["-Ao", "pid,ppid,pgid,rss,time,etime,comm"], timeout: 3)
    return r.ok ? r.out : nil
  }

  public static func slowNote(_ estimates: JSON) -> String {
    let f = estimates.entries.first?.value["factor"].or(1).jsNum ?? 1
    return f > 1 ? ", times scaled for a Mac \(toFixed(f, 1))x overbooked" : ""
  }

  static func idText(_ j: JSON) -> String { j["id"].jsText }

  public static func heldBy(_ job: JSON, _ ctx: JSON) -> String {
    let decision = ctx["decision"], estimates = ctx["estimates"], now = ctx["now"].jsNum
    let blocked = decision["blocked"][idText(job)].asString
    if blocked == "mac" { return "held by the Mac's state, not by other jobs" }
    if blocked == "stuck" { return "stuck, too big even after Headroom jobs end" }
    let ahead = jsSort(ctx["waiting"].array, Admit.inLine).filter { $0["id"] != job["id"] && Admit.inLine($0, job) < 0 }
    let parts = ctx["running"].array.map { j -> String in
      let s = decision["running"][idText(j)]
      return "running \(Format.who(j, s.truthy ? Admit.standingText(s) : "about \(Format.span(Admit.remaining(j, estimates, now))) left"))"
    } + ahead.map { "waiting \(Format.who($0))" }
    if parts.isEmpty { return "held by Headroom's queue rules" }
    return "behind other Headroom jobs: \(parts.prefix(3).joined(separator: ", "))\(parts.count > 3 ? " and \(parts.count - 3) more" : "")"
  }

  static func expected(_ job: JSON, _ ctx: JSON) -> Double? {
    Admit.expectedWait(job, waiting: ctx["waiting"].array, running: ctx["running"].array, estimates: ctx["estimates"], decision: ctx["decision"], now: ctx["now"].asDouble ?? nowMs())
  }

  public static func waitLine(_ job: JSON, _ ctx: JSON) -> String {
    let waiting = ctx["waiting"].array
    let pos = (jsSort(waiting, Admit.inLine).firstIndex { $0["id"] == job["id"] } ?? -1) + 1
    let why = roundSizes(ctx["decision"]["because"][idText(job)].or("deciding"))
    let w = expected(job, ctx)
    let next = why == "the Mac says stop" ? "it starts by itself once that clears (--max-wait N gives up)" : "it starts by itself (--force after \"run\" starts it now, --max-wait N gives up)"
    return "headroom: waiting, \(pos) of \(waiting.count) in line, \(heldBy(job, ctx)): \(why); estimated wait \(w == nil ? "unknown" : Format.span(w))\(w != nil && w != 0 ? slowNote(ctx["estimates"]) : ""); \(next)"
  }

  public static func holderText(_ h: JSON) -> String {
    "\(h["name"]) \(Format.size(h["mb"]))\(h["session"].truthy ? " (session \(h["session"]))" : "")"
  }

  static let mbRe = re("(\\d+) MB", "g")

  public static func roundSizes(_ text: JSON) -> String {
    mbRe.replace(text.isNull ? "" : text.jsText) { Format.gb(JSON.string($0[1]!).jsNum) }
  }

  public static func roundSizes(_ text: String) -> String { roundSizes(JSON.string(text)) }

  static let numRe = re("\\d+(?:\\.\\d+)?", "g")

  public static func shownKey(_ job: JSON, _ ctx: JSON) -> String {
    let d = ctx["decision"], id = idText(job)
    return "\(d["blocked"][id].asString ?? "") \(numRe.replace(d["because"][id].asString ?? "", "#"))"
  }

  static func stuckLines(_ job: JSON, _ ctx: JSON, _ n: JSON) -> [String] {
    let basis = Admit.estOf(ctx["estimates"], job)["basis"].or("guess")
    let disk = n["resource"].asString == "disk"
    return [
      "headroom: stuck: needs \(Format.gb(n["needMB"]))\(disk ? " disk" : "") (\(basis)), \(disk ? "free above the floor" : "room") \(Format.gb(n["afterMB"])) even after Headroom jobs end",
      "headroom: options: stop this, rerun with --force after \"run\"; \(disk ? "free disk space" : "use fewer workers; stop your own leftovers")",
    ]
  }

  public static func waitLines(_ job: JSON, _ ctx: JSON) -> [String] {
    let n = ctx["decision"]["need"][idText(job)]
    return ctx["decision"]["blocked"][idText(job)].asString != "stuck" || !n.truthy ? [waitLine(job, ctx)] : stuckLines(job, ctx, n)
  }

  static func name(_ sig: Int32) -> String { SIGNAL_NAMES[sig] ?? "SIG\(sig)" }

  struct Child {
    var pid: pid_t
    var group: Bool
  }

  static func ownsTerminal() -> Bool {
    [Int32(0), 1, 2].contains { isatty($0) != 0 && tcgetpgrp($0) == getpgrp() }
  }

  static func spawn(_ argv: [String], _ env: [String: String], keeper: Int32? = nil, into: [Int32]? = nil) -> Result<Child, SysError> {
    let quiet = keeper != nil || into != nil, group = !quiet && !ownsTerminal()
    var attr: posix_spawnattr_t? = nil
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    var fa: posix_spawn_file_actions_t? = nil
    posix_spawn_file_actions_init(&fa)
    defer { posix_spawn_file_actions_destroy(&fa) }
    for fd in Int32(0)...2 {
      if quiet { posix_spawn_file_actions_addopen(&fa, fd, "/dev/null", O_RDWR, 0) } else { posix_spawn_file_actions_addinherit_np(&fa, fd) }
    }
    for (n, fd) in (into ?? []).enumerated() { posix_spawn_file_actions_adddup2(&fa, fd, Int32(n + 1)) }
    if let keeper { posix_spawn_file_actions_adddup2(&fa, keeper, 3) }
    var def = sigset_t(), mask = sigset_t()
    sigemptyset(&def)
    sigemptyset(&mask)
    for s in Int32(1)...31 where s != SIGKILL && s != SIGSTOP { sigaddset(&def, s) }
    posix_spawnattr_setsigdefault(&attr, &def)
    posix_spawnattr_setsigmask(&attr, &mask)
    var flags = Int32(POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT)
    if keeper != nil { flags |= Int32(POSIX_SPAWN_SETSID) }
    if group {
      flags |= Int32(POSIX_SPAWN_SETPGROUP)
      posix_spawnattr_setpgroup(&attr, 0)
    }
    posix_spawnattr_setflags(&attr, Int16(flags))
    let cargs: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) } + [nil]
    let cenv: [UnsafeMutablePointer<CChar>?] = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
    defer {
      for p in cargs { free(p) }
      for p in cenv { free(p) }
    }
    var pid: pid_t = 0
    fflush(stdout)
    let rc = posix_spawnp(&pid, argv[0], &fa, &attr, cargs, cenv)
    if rc != 0 { return .failure(SysError(code: rc, message: "\(errnoName(rc)): \(errnoText(rc))")) }
    return .success(Child(pid: pid, group: group))
  }

  static func send(_ c: Child, _ sig: Int32) {
    if c.group { kill(-c.pid, sig) }
    kill(c.pid, sig)
  }

  static func reap(_ pid: pid_t) -> (code: Int32, signal: String?)? {
    var status: Int32 = 0
    let r = waitpid(pid, &status, WNOHANG)
    if r == 0 { return nil }
    if r < 0 { return errno == EINTR ? nil : (127, nil) }
    let low = status & 0x7f
    if low == 0 { return ((status >> 8) & 0xff, nil) }
    return (128 + low, name(low))
  }

  static func startError(_ cmd: String, _ e: SysError) -> String {
    "could not start \(cmd): \(errnoName(e.code)) (check the command name and PATH"
  }

  static func direct(_ argv: [String], _ link: Link) -> Int32 {
    let child: Child
    switch spawn(argv, Env.current) {
    case .failure(let e):
      warn("headroom: \(startError(argv[0], e)))")
      return 127
    case .success(let c): child = c
    }
    link.hang()
    _ = link.events.add(UInt(child.pid), EVFILT_PROC, EV_ONESHOT, NOTE_EXIT)
    var hits = 0
    while true {
      if let r = reap(child.pid) { return r.code }
      if case .signal(let s) = link.wait(nowMs() + 1000) {
        hits += 1
        send(child, hits > 1 ? SIGKILL : s)
      }
    }
  }

  static func failOpen(_ reason: String, _ argv: [String], _ link: Link) -> Int32 {
    warn("headroom: not measuring this run (\(reason)); running the command anyway")
    return direct(argv, link)
  }

  public struct Options {
    public var type: JobType
    public var argv: [String]
    public var label: String?
    public var priority: Double
    public var maxWait: Double?
    public var force: Bool
    public var session: String?
    public var agent: String?
    public var bg: Bool?
    public var keepTmp: Bool
    public var ownTmp: Bool
    public var quiet: Bool
    public var broken: Error?
    public var env: [String] = []
    public init(type: JobType, argv: [String], label: String? = nil, priority: Double = 0, maxWait: Double? = nil, force: Bool = false, session: String? = nil,
                keepTmp: Bool = false, ownTmp: Bool = true, quiet: Bool = false, broken: Error? = nil) {
      self.type = type
      self.argv = argv
      self.label = label
      self.priority = priority
      self.maxWait = maxWait
      self.force = force
      self.session = session
      self.keepTmp = keepTmp
      self.ownTmp = ownTmp
      self.quiet = quiet
      self.broken = broken
    }
  }

  static func openError(_ e: Error, _ dir: String) -> String {
    guard let c = posixCode(e) else { return brief(e) }
    return "\(errnoName(c)): \(errnoText(c)), mkdir '\(dir)'"
  }

  static func quit(_ sig: Int32) -> Never {
    warn("headroom: stopped by \(name(sig)) sent to headroom run while it waited (for example a command timeout); the command never started")
    exit(128 + sig)
  }

  public static func run(_ limits: JSON, _ o0: Options) -> Int32 {
    var o = o0
    let link = Link()
    link.signals()
    if let b = o.broken { return failOpen("Headroom failed while queueing: \(brief(b))", o.argv, link) }
    let owner = Tell.find(o.session, dir: link.dir)
    o.session = owner.sid
    let cwd = FileManager.default.currentDirectoryPath, exact = identity(o), dir = Hook.dirOf(cwd, Types.script(o.argv) ?? ""), key = Hook.key(dir, exact)
    var row: JSON = [
      "type": .string(o.type.name), "heavy": .number(o.type.heavy ? 1 : 0), "label": JSON(o.label), "project": .string(basename(cwd)), "session": JSON(o.session), "agent": JSON(owner.agent),
      "bg": owner.bg.map { .number($0 ? 1 : 0) } ?? .null, "cmd": .string(o.argv.joined(separator: " ").jsSlice(0, Store.CMD_LEN)), "priority": .number(o.priority), "forced": .number(o.force ? 1 : 0),
      "pid": .number(Double(getpid())), "pid_start": JSON(Native.startTime(getpid())), "arrived_at": .number(nowMs()), "cmd_key": JSON(key),
    ]
    var ask: JSON = ["ask": "run", "hint": JSON(Hints.keyOf(o.argv)), "mine": JSON(Env.get("CLAUDE_CODE_SESSION_ID")), "quiet": .bool(o.quiet), "maxWait": o.maxWait.map { .number($0) } ?? .null]
    if let key, let exact { ask["command"] = ["key": .string(key), "dir": .string(dir), "command": .string(exact.jsSlice(0, Store.CMD_LEN))] }
    var why: JSON = .null, isShown = false, isHeard = true, asked = 0.0, look = Wire.ANSWER_MS / 2, calls = 0
    link.call()
    func queued(_ t: JSON) {
      let first = row["id"].isNull
      if !first && row["id"] != t["id"] { Tell.disown(link.dir, row) }
      row["id"] = t["id"]
      if first || t["tell"] == "start" { Tell.own(link.dir, row) }
    }
    while true {
      switch link.wait(nowMs() + look) {
      case .signal(let s):
        Tell.disown(link.dir, row)
        quit(s)
      case .reached:
        ask["row"] = row
        link.send(ask)
        (isHeard, asked, look) = (false, nowMs(), 1)
      case .failed(let e): return failOpen("\(e)", o.argv, link)
      case .closed:
        calls += 1
        if calls > Wire.CALLS { return failOpen("\(Link.Fail.silent)", o.argv, link) }
        link.call(after: pow(2, Double(calls)))
        (isHeard, look) = (true, Wire.ANSWER_MS / 2)
      case .line(let t):
        isHeard = true
        switch t["tell"].asString {
        case "notes": for l in t["lines"].array { warn("headroom: \(l.jsText)") }
        case "hold":
          queued(t)
          calls = 0
          ask["quiet"] = true
          var lines = t["lines"].array.map(\.jsText)
          if t["jobs"].truthy, let held = holders(t["jobs"].array) { lines.insert(held, at: 1) }
          lines.forEach(warn)
          (isShown, why) = (true, t["why"])
        case "gaveup":
          let waited = Format.span(t["waited"]), most = jsNumber(o.maxWait ?? 0)
          tell(link.dir, row, "gaveup", "headroom: \(Tell.who(row)) gave up after \(waited) waiting (--max-wait \(most)) without running: \(roundSizes(t["why"]))")
          Tell.disown(link.dir, row)
          warn("headroom: gave up after \(waited) (--max-wait \(most)) without running the command, \(t["held"].jsText): \(t["why"].jsText); exit 75: try again later, raise --max-wait, or add --force after \"run\"")
          return 75
        case "start":
          queued(t)
          let w = (nowMs() - row["arrived_at"].jsNum) / 1000
          if isShown && w >= 2 { warn("headroom: starting after \(Format.span(w)) waiting\(why.truthy ? " (was held: \(why))" : "")") }
          if row["label"].isNull { row["label"] = t["label"] }
          return supervise(link, limits, o, row, Store.withCommand(t["estimate"], t["command"].asInt), server: t["server"].asBool)
        case "fail":
          Tell.disown(link.dir, row)
          return failOpen("Headroom failed while queueing: \(t["error"].jsText)", o.argv, link)
        default: break
        }
      default:
        if link.stopped || !isHeard && nowMs() - asked >= Wire.ANSWER_MS {
          Tell.disown(link.dir, row)
          return failOpen("\(Link.Fail.silent)", o.argv, link)
        }
        look = min(look * 2, Wire.ANSWER_MS / 2)
      }
    }
  }

  static func holders(_ jobs: [JSON]) -> String? {
    guard let all = try? Link.look(["want": "holders", "jobs": .array(jobs)], within: Wire.ANSWER_MS)["holders"].array else { return nil }
    return all.isEmpty ? nil : "headroom: held by: \(all.map(holderText).joined(separator: ", "))"
  }

  static func tell(_ dir: String, _ job: JSON, _ kind: String, _ line: String) {
    guard Tell.told(job), let db = try? Store.open(dir) else { return }
    Tell.job(db, job, kind, line)
    db.close()
  }

  static func identity(_ o: Options) -> String? {
    let env = Env.current
    return Types.identity(argv: o.argv, settings: Dictionary(o.env.map { ($0, env[$0] ?? "") }) { $1 })
  }

  static let B36 = Array("0123456789abcdefghijklmnopqrstuvwxyz")

  static func makeTmp(_ id: JSON) -> String? {
    let root = Store.tmpRoot()
    do {
      try mkdirp(root)
      var i = 0
      while true {
        let dir = joinPath(root, "j\(id)-\(String((0..<3).map { _ in B36.randomElement()! }))")
        if mkdir(dir, 0o777) == 0 { return dir }
        let e = errno
        if e == EEXIST && i < 5 { i += 1; continue }
        throw SysError(code: e, message: "\(errnoName(e)): \(errnoText(e)), mkdir '\(dir)'")
      }
    } catch {
      warn("headroom: could not make a temp folder for this run (Headroom's own problem), so TMPDIR is left as it was: \(brief(error))")
      return nil
    }
  }

  static func loadAvg() -> Double {
    var l = [Double](repeating: 0, count: 3)
    return getloadavg(&l, 3) > 0 ? l[0] : 0
  }

  static func fakeFreeGB(_ f: String) throws -> JSON {
    guard let text = readText(f) else { throw SysError(code: ENOENT, message: "ENOENT") }
    let j = try JSON.parse(text)
    return j["readings"].or(j)["disk"]["freeGB"]
  }

  static func resolve(_ cwd: String, _ p: String) -> String {
    URL(fileURLWithPath: p, relativeTo: URL(fileURLWithPath: cwd, isDirectory: true)).standardizedFileURL.path
  }

  static func supervise(_ link: Link, _ limits: JSON, _ o: Options, _ job0: JSON, _ estimate: JSON, server: Bool?) -> Int32 {
    let q = limits["queue"], argv = o.argv, cwd = FileManager.default.currentDirectoryPath, note: (String) -> Void = o.quiet ? { _ in } : warn
    var job = job0
    let watch = limits["watch"].array.map { (name: $0.jsText, dir: resolve(cwd, $0.jsText)) }
    let before = [Measure.du(cwd, q["duSeconds"].jsNum)] + watch.map { Measure.du($0.dir, q["duSeconds"].jsNum) }
    if case .signal(let s) = link.wait(0) {
      Tell.disown(link.dir, job)
      quit(s)
    }
    let tmp = o.ownTmp ? makeTmp(job["id"]) : nil
    var recordError: String? = nil
    let cores = Double(Swift.max(1, ProcessInfo.processInfo.processorCount))
    let free0 = Read.readDisk()?["freeBytes"].asDouble
    let swap0 = Measure.swapMB()
    let loadStart = loadAvg() / cores
    let start = nowMs()
    let seen = PidMap<Double>(), members = Members()
    var samples: [JSON] = []
    var peak = 0.0, cpuS = 0.0, exited = false
    var minFree = free0
    var swapAtPeak: JSON = 0
    var loadSum = loadStart, loadN = 1.0, quietMax = 0.0, warned = false, late = false, stalls = 0
    let mayServe = !Servers.ends(o.type.name)
    var isCalm = server == true, ports: [Int] = [], isServer = false, listened = -Double.infinity
    let usualS = estimate["usualMinutes"].or(estimate["minutes"]).or(0).jsNum * 60
    let guessed = !estimate.truthy || estimate["source"].asString == "guess"
    var env = Env.current
    if let tmp { env["TMPDIR"] = tmp + "/" }
    var child: Child? = nil
    var spawnError: SysError? = nil
    switch spawn(argv, env) {
    case .success(let c): child = c
    case .failure(let e): spawnError = e
    }
    let childPid: Double? = child.map { Double($0.pid) }
    let sampleMs = q["sampleSeconds"].jsNum * 1000
    func update(_ fields: JSON) {
      for (k, v) in fields.entries { job[k] = v }
      link.send(["ask": "fields", "fields": fields])
    }
    update(["child_pid": JSON(childPid), "child_start": JSON(child.flatMap { Native.startTime($0.pid) }), "free_before": JSON(free0), "tmp_dir": JSON(tmp), "started_at": .number(start)])
    func disk() {
      guard let f = Read.readDisk()?["freeBytes"].asDouble else { return }
      if minFree == nil || f < minFree! {
        minFree = f
        let s = Measure.swapMB()
        swapAtPeak = s.isNull || swap0.isNull ? .null : .number(Swift.max(0, s.jsNum - swap0.jsNum))
      }
    }
    func sample() {
      let rows = childPid != nil ? liveRows() : nil
      let now = nowMs()
      var foot: JSON = .null
      if let rows {
        let u = treeUsage(rows, exited ? nil : childPid, seen, members, foot: { Native.footprint(pid_t($0)) })
        peak = Swift.max(peak, u.footMB)
        foot = .number(u.footMB)
        cpuS = Swift.max(cpuS, u.cpuS)
        samples.append(["t": .number(now), "cpuS": .number(cpuS)])
        while samples.count > 2 && cpuS - samples[1]["cpuS"].jsNum >= 1 { samples.removeFirst() }
      }
      disk()
      let load = loadAvg() / cores
      loadSum += load
      loadN += 1
      let quiet = Measure.quietFor(samples)
      quietMax = Swift.max(quietMax, quiet)
      let isQuiet = quiet >= q["stallSeconds"].jsNum
      isCalm = isCalm || isQuiet
      let ov = Report.overdueOf((now - start) / 1000, usualS * Swift.min(q["maxSlowdown"].jsNum, Swift.max(1, load)), .bool(guessed), q)
      if mayServe && isCalm && (server != false || isServer || ov["overdue"].truthy), let rows { ports = Set(tree(rows, exited ? nil : childPid, members).flatMap { Native.ports(pid_t($0)) }).sorted() }
      isServer = isServer || !ports.isEmpty
      if !ports.isEmpty { listened = now }
      let serves = now - listened < q["stallSeconds"].jsNum * 1000, stalled = isQuiet && !serves
      if stalled && !warned {
        stalls += 1
        warn("headroom: this command used almost no CPU for \(Format.roughSpan(quiet)): it may be stalled or waiting on something; Headroom leaves it running")
        tell(link.dir, job, "stalled\(stalls)", "headroom: \(Tell.who(job)) used almost no CPU for \(Format.roughSpan(quiet)): it may be stalled; slot freed, Headroom leaves it running")
      }
      if !isQuiet && warned && !serves { tell(link.dir, job, "resumed\(stalls)", "headroom: \(Tell.who(job)) uses CPU again; slot taken again") }
      warned = stalled
      let isOver = ov["overdue"].truthy && !serves
      if isOver && !late {
        warn("headroom: this command is \(Report.overdueText(ov)); Headroom leaves it running")
        tell(link.dir, job, "overdue", "headroom: \(Tell.who(job)) is \(Report.overdueText(ov)); slot freed, Headroom leaves it running")
      }
      late = late || isOver
      update(["peak_mb": .number(peak), "cpu_s": .number(cpuS), "quiet_s": isQuiet ? .number(jsRound(quiet)) : .null, "foot_mb": foot, "ports": Servers.text(ports)])
    }
    func treeNow() -> Set<Double> {
      guard let p = childPid else { return [] }
      guard let rows = liveRows() else { return exited ? [] : [p] }
      return tree(rows, exited ? nil : p, members)
    }
    func killTree() {
      for p in treeNow() { kill(pid_t(p), SIGKILL) }
      if let c = child {
        if c.group { kill(-c.pid, SIGKILL) }
        if !exited { kill(c.pid, SIGKILL) }
      }
    }
    var stopSig: String? = nil
    var stopUntil: Double? = nil
    var hits = 0
    func onSignal(_ sig: Int32) {
      hits += 1
      if hits > 1 { killTree(); return }
      stopSig = name(sig)
      if !exited, let c = child { send(c, sig) }
      stopUntil = nowMs() + q["stopGraceSeconds"].or(10).jsNum * 1000
    }
    var code: Int32 = 127
    var signal: String? = nil
    var why: String? = nil
    if let c = child {
      _ = link.events.add(UInt(c.pid), EVFILT_PROC, EV_ONESHOT, NOTE_EXIT)
      var next = start + 250, rejoin = 1.0
      while true {
        if let r = reap(c.pid) {
          code = r.code
          signal = r.signal
          exited = true
          break
        }
        switch link.wait(min(next, stopUntil ?? .infinity)) {
        case .signal(let s): onSignal(s)
        case .closed: link.call(after: rejoin)
        case .reached:
          rejoin = 1
          job["state"] = "running"
          link.send(["ask": "back", "row": job])
        case .failed:
          link.call(after: rejoin)
          rejoin = min(rejoin * 2, 60000)
        default: break
        }
        if let u = stopUntil, nowMs() >= u {
          killTree()
          stopUntil = nil
        }
        if nowMs() >= next {
          sample()
          next = nowMs() + sampleMs
        }
      }
    } else if let e = spawnError {
      why = "\(startError(argv[0], e)); nothing ran)"
    }
    let durationS = (nowMs() - start) / 1000
    if stopUntil != nil {
      while true {
        if case .signal = link.wait(nowMs() + 300) { killTree() }
        if treeNow().isEmpty { break }
        if let u = stopUntil, nowMs() >= u { killTree(); break }
      }
    }
    if let stopSig { warn("headroom: stopped by \(stopSig) sent to headroom run (for example a command timeout); the command was stopped too") }
    if let why { warn("headroom: \(why)") }
    link.send(["ask": "over"])
    let finalRows = childPid != nil ? liveRows(names: true) : nil
    let left: [JSON]
    if let finalRows { left = stillAlive(finalRows, childPid, members) }
    else { left = members.keys.filter { $0 != childPid && Store.alive(.number($0)) }.map { ["pid": .number($0), "name": "?"] } }
    disk()
    let swapEnd = Measure.swapMB()
    var stats: JSON = [
      "status": "done", "durationS": .number(durationS), "peakMB": .number(peak), "memBasis": childPid != nil ? "footprint" : .null, "cpuS": .number(cpuS), "exitCode": .number(Double(code)), "signal": JSON(signal),
      "pgid": JSON(childPid), "stoppedBy": JSON(stopSig),
      "diskPeakMB": free0 == nil || minFree == nil ? .null : .number(Swift.max(0, jsRound((free0! - minFree!) / 1e6))), "diskPeakSwapMB": swapAtPeak,
      "swapGrewMB": swapEnd.isNull || swap0.isNull ? .null : .number(swapEnd.jsNum - swap0.jsNum),
      "loadStart": .number(jsRound(loadStart * 100) / 100), "loadAvg": .number(jsRound((loadSum / loadN) * 100) / 100),
      "coresUsed": durationS > 0 ? .number(jsRound((cpuS / durationS) * 10) / 10) : .null, "quietMaxS": .number(jsRound(quietMax)),
      "estMinutes": estimate["usualMinutes"].or(estimate["minutes"]), "estMemMB": estimate["memMB"], "estBasis": estimate["basis"],
      "leftAlive": JSON(left.count), "leftProcs": left.isEmpty ? .null : .array(left), "overdue": .bool(late && !isServer),
    ]
    if isServer { stats["server"] = true }
    stats["instantFail"] = .bool(Report.isInstant(stats, q))
    stats["endedAt"] = .number(nowMs())
    stats["instantMinutes"] = q["instantFailWindowMinutes"]
    var measured: JSON = ["duBefore": before[0]["ms"]]
    if let tmp {
      let w = Measure.walk(tmp, maxEntries: q["walkMaxEntries"].jsNum, maxMs: q["walkSeconds"].jsNum * 1000)
        measured["walk"] = w["ms"]
      var state = !left.isEmpty ? "kept, still in use" : o.keepTmp ? "kept (--keep-tmp)" : w["files"].truthy || w["atLeast"].truthy ? "kept" : "removed"
      if state == "removed" {
        do { try FileManager.default.removeItem(atPath: tmp) } catch { state = "kept, could not remove (\(codeOf(error) ?? brief(error)))" }
      }
      for (k, v) in [("tmpLeftMB", w["mb"]), ("tmpFiles", w["files"]), ("tmpAtLeast", w["atLeast"]), ("tmpState", JSON.string(state)), ("tmpPath", JSON.string(tmp))] { stats[k] = v }
    }
    let after = [Measure.du(cwd, q["duSeconds"].jsNum)] + watch.map { Measure.du($0.dir, q["duSeconds"].jsNum) }
    measured["duAfter"] = after[0]["ms"]
    func grew(_ i: Int) -> JSON {
      before[i]["mb"].isNull || after[i]["mb"].isNull ? .null : .number(jsRound((after[i]["mb"].jsNum - before[i]["mb"].jsNum) * 10) / 10)
    }
    stats["cwdGrewMB"] = grew(0)
    if !watch.isEmpty { stats["watchGrew"] = JSON(watch.enumerated().map { ($0.element.name, grew($0.offset + 1)) }) }
    stats["measureMs"] = measured
    job["started_at"] = .number(start)
    job["state"] = "finishing"
    let saved = finish(link, ["ask": "done", "row": job, "stats": stats], &recordError)
    var freeGB: JSON = .null
    if let f = Env.get("HEADROOM_FAKE_READING") { freeGB = (try? fakeFreeGB(f)) ?? .null } else { freeGB = Read.readDisk()?["freeGB"] ?? .null }
    var instantOthers: JSON = .null
    if saved["instant"].isArray {
      instantOthers = .array(saved["instant"].array.filter { x in x["id"] != saved["run"] && !(job["session"].truthy && x["session"] == job["session"]) })
    }
    var row = stats
    row["type"] = .string(o.type.name)
    row["waitedS"] = .number((start - job["arrived_at"].jsNum) / 1000)
    row["instantOthers"] = instantOthers
    for l in Report.endLines(row, ["freeGB": freeGB, "limits": limits]) { (l.hasPrefix("headroom: attention") ? warn : note)(l) }
    tell(link.dir, job, "finished", Tell.finishedLine(job, row))
    Tell.disown(link.dir, job)
    if let e = recordError {
      warn("headroom: could not record the run: \(e) (Headroom's own problem; the command's output and exit code are unaffected)")
    }
    return code
  }

  static func finish(_ link: Link, _ done: JSON, _ error: inout String?) -> JSON {
    if link.fd < 0 { link.call() }
    link.send(done)
    var step = 1.0, until = nowMs() + (link.fd < 0 ? Wire.START_MS : Wire.ANSWER_MS), calls = 0
    while nowMs() < until {
      switch link.wait(min(until, nowMs() + step)) {
      case .line(let t):
        if t["tell"] == "fail" { error = t["error"].jsText }
        if ["noted", "fail"].contains(t["tell"].asString) { return t }
      case .closed:
        calls += 1
        if calls > Wire.CALLS {
          error = "\(Link.Fail.silent)"
          return .null
        }
        link.call(after: pow(2, Double(calls)))
        until = nowMs() + Wire.START_MS
      case .reached:
        link.send(done)
        until = nowMs() + Wire.ANSWER_MS
      case .failed(let e):
        error = "\(e)"
        return .null
      default:
        if link.stopped { return .null }
        step = min(step * 2, Wire.ANSWER_MS / 2)
      }
    }
    return .null
  }
}
