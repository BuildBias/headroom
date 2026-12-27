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

  static func stuckLines(_ job: JSON, _ ctx: JSON, _ n: JSON, _ held: [String] = []) -> [String] {
    let basis = Admit.estOf(ctx["estimates"], job)["basis"].or("guess")
    let disk = n["resource"].asString == "disk"
    return ["headroom: stuck: needs \(Format.gb(n["needMB"]))\(disk ? " disk" : "") (\(basis)), \(disk ? "free above the floor" : "room") \(Format.gb(n["afterMB"])) even after Headroom jobs end"]
      + held
      + ["headroom: options: stop this, rerun with --force after \"run\"; \(disk ? "free disk space" : "use fewer workers; stop your own leftovers")"]
  }

  public static func waitLines(_ job: JSON, _ ctx: JSON, _ holders: [JSON] = []) -> [String] {
    let n = ctx["decision"]["need"][idText(job)]
    let held = n["resource"].asString == "memory" && !holders.isEmpty ? ["headroom: held by: \(holders.map(holderText).joined(separator: ", "))"] : []
    if ctx["decision"]["blocked"][idText(job)].asString != "stuck" || !n.truthy { return [waitLine(job, ctx)] + held }
    return stuckLines(job, ctx, n, held)
  }

  public static func step(_ db: Database, _ limits: JSON, _ types: TypeSet, _ me: Double?, asked: [JSON] = [], admit: Bool = true, fresh: Bool = false, every: Double = 0) throws -> JSON {
    let r = try Store.reading(db, limits, fresh: fresh)
    var seen: Shadow.Ctx? = nil
    let st: JSON = try db.tx {
      let now = nowMs()
      if let me { try Store.beat(db, me, now, every: every) }
      try Store.sweep(db, now)
      let q = try Store.queue(db)
      let waiting = q["waiting"].array, running = q["running"].array
      let estimates = try Store.estimates(db, types, limits, for: waiting + running + asked, counted: !asked.isEmpty)
      let decision = Admit.decide(waiting: waiting, running: running, reading: r["readings"], verdict: r["verdict"], estimates: estimates, limits: limits, now: now)
      seen = Shadow.Ctx(waiting: waiting, running: running, reading: r["readings"], verdict: r["verdict"], estimates: estimates, limits: limits, now: now, decision: decision)
      if admit {
        for jid in decision["admit"].array {
          try db.prepare("UPDATE jobs SET state = 'running', started_at = ? WHERE id = ? AND state = 'waiting'").run(.number(now), jid)
        }
      }
      let mine = try me.flatMap { try db.prepare("SELECT state FROM jobs WHERE id = ?").get(.number($0)) }
      var out: JSON = ["now": .number(now)]
      if admit && !decision["admit"].array.isEmpty {
        for (k, v) in try Store.queue(db).entries { out[k] = v }
      } else {
        out["waiting"] = .array(waiting)
        out["running"] = .array(running)
      }
      out["estimates"] = estimates
      out["decision"] = decision
      out["reading"] = r
      out["state"] = mine?["state"] ?? .null
      return out
    }
    if admit && !st["decision"]["admit"].array.isEmpty { Store.wake(db.dir) }
    if admit, let seen { _ = try? Shadow.shadowStep(db, seen) }
    return st
  }

  final class SignalBox: @unchecked Sendable {
    static let shared = SignalBox()
    private let lock = NSLock()
    private var pending: [Int32] = []
    private var sources: [DispatchSourceSignal] = []
    private var installed = false

    func install() {
      lock.lock()
      defer { lock.unlock() }
      if installed { return }
      installed = true
      signal(SIGPIPE, SIG_IGN)
      for (_, s) in SIGNALS {
        signal(s, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: s, queue: .global())
        src.setEventHandler { [unowned src] in self.push(s, Int(src.data)) }
        src.resume()
        sources.append(src)
      }
    }

    private func push(_ s: Int32, _ n: Int) {
      lock.lock()
      for _ in 0..<Swift.max(1, n) { pending.append(s) }
      lock.unlock()
    }

    func take() -> [Int32] {
      lock.lock()
      defer { lock.unlock() }
      let p = pending
      pending = []
      return p
    }
  }

  static func name(_ sig: Int32) -> String { SIGNAL_NAMES[sig] ?? "SIG\(sig)" }

  final class Waker: @unchecked Sendable {
    private let lock = NSLock()
    private var hit = false, moved = false
    private var src: DispatchSourceFileSystemObject? = nil
    let file: String

    init(_ dir: String) {
      file = Store.wakeFile(dir)
      watch()
    }

    deinit { src?.cancel() }

    private func watch() {
      src?.cancel()
      src = nil
      let made = open(file, O_WRONLY | O_CREAT, 0o644)
      if made >= 0 { close(made) }
      let fd = open(file, O_EVTONLY)
      guard fd >= 0 else { return }
      let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .attrib, .extend, .delete, .rename], queue: .global())
      s.setEventHandler { [weak self, unowned s] in
        guard let self else { return }
        let gone = !s.data.isDisjoint(with: [.delete, .rename])
        self.lock.lock()
        self.hit = true
        if gone { self.moved = true }
        self.lock.unlock()
      }
      s.setCancelHandler { close(fd) }
      s.resume()
      src = s
    }

    func take() -> Bool {
      lock.lock()
      let h = hit, m = moved
      hit = false
      moved = false
      lock.unlock()
      if m { watch() }
      return h
    }
  }

  static func pause(_ ms: Double, _ woke: () -> Bool = { false }) -> Int32? {
    let until = nowMs() + ms
    while true {
      if let s = SignalBox.shared.take().first { return s }
      if woke() { return nil }
      let left = until - nowMs()
      if left <= 0 { return nil }
      usleep(useconds_t(Swift.min(left, 20) * 1000))
    }
  }

  struct Child {
    var pid: pid_t
    var group: Bool
  }

  static func ownsTerminal() -> Bool {
    [Int32(0), 1, 2].contains { isatty($0) != 0 && tcgetpgrp($0) == getpgrp() }
  }

  static func spawn(_ argv: [String], _ env: [String: String]) -> Result<Child, SysError> {
    let group = !ownsTerminal()
    var attr: posix_spawnattr_t? = nil
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    var fa: posix_spawn_file_actions_t? = nil
    posix_spawn_file_actions_init(&fa)
    defer { posix_spawn_file_actions_destroy(&fa) }
    for fd in Int32(0)...2 { posix_spawn_file_actions_addinherit_np(&fa, fd) }
    var def = sigset_t(), mask = sigset_t()
    sigemptyset(&def)
    sigemptyset(&mask)
    for s in Int32(1)...31 where s != SIGKILL && s != SIGSTOP { sigaddset(&def, s) }
    posix_spawnattr_setsigdefault(&attr, &def)
    posix_spawnattr_setsigmask(&attr, &mask)
    var flags = Int32(POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT)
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

  static func direct(_ argv: [String]) -> Int32 {
    SignalBox.shared.install()
    let child: Child
    switch spawn(argv, Env.current) {
    case .failure(let e):
      warn("headroom: \(startError(argv[0], e)))")
      return 127
    case .success(let c): child = c
    }
    var hits = 0
    while true {
      for s in SignalBox.shared.take() {
        hits += 1
        send(child, hits > 1 ? SIGKILL : s)
      }
      if let r = reap(child.pid) { return r.code }
      usleep(20000)
    }
  }

  static func failOpen(_ reason: String, _ argv: [String], _ leave: () -> Void) -> Int32 {
    leave()
    warn("headroom: not measuring this run (\(reason)); running the command anyway")
    let code = direct(argv)
    leave()
    return code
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

  enum Queued {
    case admitted(Double, JSON)
    case code(Int32)
    case failOpen(String)
  }

  static func openError(_ e: Error, _ dir: String) -> String {
    guard let c = posixCode(e) else { return brief(e) }
    return "\(errnoName(c)): \(errnoText(c)), mkdir '\(dir)'"
  }

  public static func run(_ limits: JSON, _ types: TypeSet, _ o0: Options) -> Int32 {
    var o = o0
    SignalBox.shared.install()
    let note: (String) -> Void = o.quiet ? { _ in } : warn
    var db: Database? = nil
    var jobId: Double? = nil
    let leave = {
      if let db, let jobId {
        _ = try? db.prepare("DELETE FROM jobs WHERE id = ?").run(.number(jobId))
        Tell.disown(db.dir, ["id": .number(jobId), "session": JSON(o.session)])
        Store.wake(db.dir)
      }
    }
    let quit = { (sig: Int32) -> Never in
      leave()
      warn("headroom: stopped by \(name(sig)) sent to headroom run while it waited (for example a command timeout); the command never started")
      exit(128 + sig)
    }
    let cwd = FileManager.default.currentDirectoryPath
    var res: Queued? = nil
    do {
      if let b = o.broken { throw b }
      do {
        db = try Store.open()
      } catch {
        res = .failOpen("Headroom's state database could not be opened: \(openError(error, Store.stateDir()))")
      }
      if let db {
        let owner = Tell.find(o.session, dir: db.dir)
        o.session = owner.sid
        o.agent = owner.agent
        o.bg = owner.bg
        _ = try? Residue.expire(db, limits)
        if o.label == nil, let key = Hints.keyOf(o.argv) {
          if let name = try? Hints.findHint(db, .string(key), session: JSON(o.session), mine: JSON(Env.get("CLAUDE_CODE_SESSION_ID"))), name.truthy { o.label = name.jsText }
        }
        if !o.quiet {
          do {
            try Notes.touch(db)
            for l in Notes.noteLines(try Notes.active(db, project: .string(basename(cwd)), notSession: JSON(o.session)), 3) { warn("headroom: \(l)") }
          } catch {}
        }
        res = try queueUp(db, limits, types, o, quit) { jobId = $0 }
      }
    } catch {
      res = .failOpen("Headroom failed while queueing: \(brief(error))")
    }
    switch res ?? .failOpen("Headroom failed while queueing") {
    case .code(let c): return c
    case .failOpen(let reason):
      if let s = SignalBox.shared.take().first { quit(s) }
      return failOpen(reason, o.argv, leave)
    case .admitted(let id, let st):
      let key = commandKey(o, cwd)
      let estimate = Store.withCommand(Estimate.estimateOf(st["estimates"], o.type.name, .string(basename(cwd)), key: key), Store.commandId(db!, key))
      return supervise(db!, limits, id, o, estimate, note, leave, quit)
    }
  }

  static func identity(_ o: Options) -> String? {
    let env = Env.current
    return Types.identity(argv: o.argv, settings: Dictionary(o.env.map { ($0, env[$0] ?? "") }) { $1 })
  }

  static func commandKey(_ o: Options, _ cwd: String) -> String? {
    Hook.key(Hook.dirOf(cwd, Types.script(o.argv) ?? ""), identity(o))
  }

  static func queueUp(_ db: Database, _ limits: JSON, _ types: TypeSet, _ o: Options, _ quit: (Int32) -> Never, _ setId: (Double) -> Void) throws -> Queued {
    let q = limits["queue"]
    let arrived = nowMs()
    let cwd = FileManager.default.currentDirectoryPath
    let cmdKey = commandKey(o, cwd)
    if let cmdKey, let exact = identity(o) {
      try db.prepare("INSERT OR IGNORE INTO commands (key, dir, command) VALUES (?, ?, ?)")
        .run(.string(cmdKey), .string(Hook.dirOf(cwd, Types.script(o.argv) ?? "")), .string(exact.jsSlice(0, Store.CMD_LEN)))
    }
    let id = Double(try db.prepare("""
      INSERT INTO jobs (state, type, heavy, label, project, session, agent, bg, cmd, priority, forced, pid, pid_start, arrived_at, heartbeat, cmd_key)
          VALUES ('waiting', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      """).run(.string(o.type.name), .number(o.type.heavy ? 1 : 0), JSON(o.label), .string(basename(cwd)), JSON(o.session), JSON(o.agent), o.bg.map { .number($0 ? 1 : 0) } ?? .null,
               .string(o.argv.joined(separator: " ").jsSlice(0, Store.CMD_LEN)), .number(o.priority), .number(o.force ? 1 : 0), .number(Double(getpid())),
               JSON(Native.startTime(getpid())), .number(arrived), .number(arrived), JSON(cmdKey)).lastInsertRowid)
    setId(id)
    Tell.own(db.dir, ["id": .number(id), "session": JSON(o.session), "bg": o.bg.map { .number($0 ? 1 : 0) } ?? .null])
    let key = jsNumber(id)
    var shown = 0.0, polled = arrived
    var lastWhy: JSON = .null
    var lastKey: String? = nil
    let waker = Waker(db.dir)
    var woke = false
    let pollEnv = Env.get("HEADROOM_POLL_SECONDS").map { JSON.string($0).jsNum } ?? 0
    let pollMs = (pollEnv.isNaN || pollEnv == 0 ? q["pollSeconds"].jsNum : pollEnv) * 1000
    while true {
      if let s = SignalBox.shared.take().first { quit(s) }
      let st = try step(db, limits, types, id, fresh: woke, every: pollMs)
      if st["state"].asString == "running" {
        let w = (nowMs() - arrived) / 1000
        if shown != 0 && w >= 2 { warn("headroom: starting after \(Format.span(w)) waiting\(lastWhy.truthy ? " (was held: \(lastWhy))" : "")") }
        return .admitted(id, st)
      }
      if st["state"].isNull { return .failOpen("its place in the queue disappeared, removed by another Headroom process") }
      if st["decision"]["blocked"][key].asString == "queue" {
        _ = try? db.prepare("UPDATE jobs SET queue_wait_s = COALESCE(queue_wait_s, 0) + ? WHERE id = ?").run(.number((st["now"].jsNum - polled) / 1000), .number(id))
      }
      polled = st["now"].jsNum
      guard let me = st["waiting"].array.first(where: { $0["id"].asDouble == id }) else { throw JSONError(message: "Cannot read properties of undefined (reading 'id')") }
      let waited = (nowMs() - arrived) / 1000
      if let maxWait = o.maxWait, waited >= maxWait {
        let row = try? db.prepare("SELECT * FROM jobs WHERE id = ?").get(.number(id))
        _ = try? db.prepare("DELETE FROM jobs WHERE id = ?").run(.number(id))
        Store.wake(db.dir)
        if let row {
          Tell.job(db, row, "gaveup", "headroom: \(Tell.who(row)) gave up after \(Format.span(waited)) waiting (--max-wait \(jsNumber(maxWait))) without running: \(roundSizes(st["decision"]["because"][key].or("not admitted")))")
          Tell.disown(db.dir, row)
        }
        warn("headroom: gave up after \(Format.span(waited)) (--max-wait \(jsNumber(maxWait))) without running the command, \(heldBy(me, st)): \(st["decision"]["because"][key].or("not admitted")); exit 75: try again later, raise --max-wait, or add --force after \"run\"")
        return .code(75)
      }
      let why = st["decision"]["because"][key]
      let shownNow = shownKey(me, st)
      if shown == 0 || shownNow != lastKey || st["now"].jsNum - shown >= q["statusEverySeconds"].jsNum * 1000 {
        var holders: [JSON] = []
        if st["decision"]["need"][key]["resource"].asString == "memory" {
          holders = Holders.holdersFor(st["reading"], st["waiting"].array + st["running"].array, db.dir)
        }
        for l in waitLines(me, st, holders) { warn(l) }
        shown = st["now"].jsNum
        lastWhy = why
        lastKey = shownNow
      }
      let ms = o.maxWait.map { Swift.max(10, Swift.min(pollMs, $0 * 1000 - (nowMs() - arrived))) } ?? pollMs
      if let s = pause(ms, { woke = waker.take(); return woke }) { quit(s) }
    }
  }

  static let B36 = Array("0123456789abcdefghijklmnopqrstuvwxyz")

  static func makeTmp(_ db: Database, _ id: Double) -> String? {
    let root = Store.tmpRoot()
    do {
      try mkdirp(root)
      var i = 0
      while true {
        let dir = joinPath(root, "j\(jsNumber(id))-\(String((0..<3).map { _ in B36.randomElement()! }))")
        if mkdir(dir, 0o777) != 0 {
          let e = errno
          if e == EEXIST && i < 5 { i += 1; continue }
          throw SysError(code: e, message: "\(errnoName(e)): \(errnoText(e)), mkdir '\(dir)'")
        }
        try db.prepare("UPDATE jobs SET tmp_dir = ? WHERE id = ?").run(.string(dir), .number(id))
        return dir
      }
    } catch {
      warn("headroom: could not make a temp folder for this run (Headroom's own problem), so TMPDIR is left as it was: \(brief(error))")
      _ = try? db.prepare("UPDATE jobs SET tmp_dir = NULL WHERE id = ?").run(.number(id))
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

  static func supervise(_ db: Database, _ limits: JSON, _ id: Double, _ o: Options, _ estimate: JSON, _ note: (String) -> Void, _ leave: () -> Void, _ quit: (Int32) -> Never) -> Int32 {
    let q = limits["queue"]
    let argv = o.argv
    let cwd = FileManager.default.currentDirectoryPath
    var job: JSON = .null
    var tmp: String? = nil
    var watch: [(name: String, dir: String)] = []
    var before: [JSON] = []
    do {
      watch = limits["watch"].array.map { ($0.jsText, resolve(cwd, $0.jsText)) }
      guard let j = try db.prepare("SELECT * FROM jobs WHERE id = ?").get(.number(id)) else {
        throw JSONError(message: "its place in the queue disappeared, removed by another Headroom process")
      }
      job = j
      tmp = o.ownTmp ? makeTmp(db, id) : nil
      _ = try? Store.beat(db, id, nowMs(), every: q["duSeconds"].jsNum * 1000 * Double(1 + watch.count))
      before = [Measure.du(cwd, q["duSeconds"].jsNum)] + watch.map { Measure.du($0.dir, q["duSeconds"].jsNum) }
    } catch {
      if let tmp { try? FileManager.default.removeItem(atPath: tmp) }
      if let s = SignalBox.shared.take().first { quit(s) }
      return failOpen("Headroom failed before starting the command: \(brief(error))", argv, leave)
    }
    if let s = SignalBox.shared.take().first {
      if let tmp { try? FileManager.default.removeItem(atPath: tmp) }
      quit(s)
    }
    var recordError: Error? = nil
    func guarded<T>(_ fn: () throws -> T) -> T? {
      do { return try fn() } catch { if recordError == nil { recordError = error }; return nil }
    }
    let cores = Double(Swift.max(1, ProcessInfo.processInfo.processorCount))
    let free0: Double? = guarded { () throws -> Double in
      guard let d = Read.readDisk() else { throw SysError(code: EIO, message: "could not read free disk space") }
      return d["freeBytes"].jsNum
    }
    let swap0 = Measure.swapMB()
    let loadStart = loadAvg() / cores
    let start = nowMs()
    let seen = PidMap<Double>(), members = Members()
    var samples: [JSON] = []
    var peak = 0.0, cpuS = 0.0, exited = false
    var minFree = free0
    var swapAtPeak: JSON = 0
    var loadSum = loadStart, loadN = 1.0, quietMax = 0.0, warned = false, late = false, stalls = 0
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
    func beat(_ every: Double, _ set: String = "", _ args: [JSON] = []) { _ = try? Store.beat(db, id, nowMs(), every: every, set, args) }
    beat(sampleMs + 250, ", child_pid = ?, child_start = ?, free_before = ?", [JSON(childPid), JSON(child.flatMap { Native.startTime($0.pid) }), JSON(free0)])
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
      Store.sampleMemory(db, now, every: sampleMs)
      let load = loadAvg() / cores
      loadSum += load
      loadN += 1
      let quiet = Measure.quietFor(samples)
      quietMax = Swift.max(quietMax, quiet)
      let stalled = quiet >= q["stallSeconds"].jsNum
      if stalled && !warned {
        stalls += 1
        warn("headroom: this command used almost no CPU for \(Format.roughSpan(quiet)): it may be stalled or waiting on something; Headroom leaves it running")
        Tell.job(db, job, "stalled\(stalls)", "headroom: \(Tell.who(job)) used almost no CPU for \(Format.roughSpan(quiet)): it may be stalled; slot freed, Headroom leaves it running")
      }
      if !stalled && warned { Tell.job(db, job, "resumed\(stalls)", "headroom: \(Tell.who(job)) uses CPU again; slot taken again") }
      warned = stalled
      let ov = Report.overdueOf((now - start) / 1000, usualS * Swift.min(q["maxSlowdown"].jsNum, Swift.max(1, load)), .bool(guessed), q)
      if ov["overdue"].truthy && !late {
        warn("headroom: this command is \(Report.overdueText(ov)); Headroom leaves it running")
        Tell.job(db, job, "overdue", "headroom: \(Tell.who(job)) is \(Report.overdueText(ov)); slot freed, Headroom leaves it running")
      }
      late = late || ov["overdue"].truthy
      beat(sampleMs, ", peak_mb = ?, cpu_s = ?, quiet_s = ?, foot_mb = ?", [.number(peak), .number(cpuS), stalled ? .number(jsRound(quiet)) : .null, foot])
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
      var next = start + 250
      while true {
        for s in SignalBox.shared.take() { onSignal(s) }
        if let r = reap(c.pid) {
          code = r.code
          signal = r.signal
          exited = true
          break
        }
        if let u = stopUntil, nowMs() >= u {
          killTree()
          stopUntil = nil
        }
        if nowMs() >= next {
          sample()
          next = nowMs() + sampleMs
        }
        usleep(20000)
      }
    } else if let e = spawnError {
      why = "\(startError(argv[0], e)); nothing ran)"
    }
    let durationS = (nowMs() - start) / 1000
    if stopUntil != nil {
      while true {
        usleep(300000)
        beat(300)
        if !SignalBox.shared.take().isEmpty { killTree() }
        if treeNow().isEmpty { break }
        if let u = stopUntil, nowMs() >= u { killTree(); break }
      }
    }
    if let stopSig { warn("headroom: stopped by \(stopSig) sent to headroom run (for example a command timeout); the command was stopped too") }
    if let why { warn("headroom: \(why)") }
    let stepMs = Swift.max(q["duSeconds"].jsNum * Double(1 + watch.count), q["walkSeconds"].jsNum) * 1000
    _ = guarded { try db.prepare("UPDATE jobs SET state = 'finishing' WHERE id = ?").run(.number(id)) }
    beat(stepMs)
    Store.wake(db.dir)
    let finalRows = childPid != nil ? liveRows(names: true) : nil
    let left: [JSON]
    if let finalRows { left = stillAlive(finalRows, childPid, members) }
    else { left = members.keys.filter { $0 != childPid && Store.alive(.number($0)) }.map { ["pid": .number($0), "name": "?"] } }
    disk()
    beat(stepMs)
    let swapEnd = Measure.swapMB()
    var stats: JSON = [
      "status": "done", "durationS": .number(durationS), "peakMB": .number(peak), "memBasis": childPid != nil ? "footprint" : .null, "cpuS": .number(cpuS), "exitCode": .number(Double(code)), "signal": JSON(signal),
      "pgid": JSON(childPid), "stoppedBy": JSON(stopSig),
      "diskPeakMB": free0 == nil || minFree == nil ? .null : .number(Swift.max(0, jsRound((free0! - minFree!) / 1e6))), "diskPeakSwapMB": swapAtPeak,
      "swapGrewMB": swapEnd.isNull || swap0.isNull ? .null : .number(swapEnd.jsNum - swap0.jsNum),
      "loadStart": .number(jsRound(loadStart * 100) / 100), "loadAvg": .number(jsRound((loadSum / loadN) * 100) / 100),
      "coresUsed": durationS > 0 ? .number(jsRound((cpuS / durationS) * 10) / 10) : .null, "quietMaxS": .number(jsRound(quietMax)),
      "estMinutes": estimate["usualMinutes"].or(estimate["minutes"]), "estMemMB": estimate["memMB"], "estBasis": estimate["basis"],
      "leftAlive": JSON(left.count), "leftProcs": left.isEmpty ? .null : .array(left), "overdue": .bool(late),
    ]
    stats["instantFail"] = .bool(Report.isInstant(stats, q))
    var measured: JSON = ["duBefore": before[0]["ms"]]
    if let tmp {
      let w = Measure.walk(tmp, maxEntries: q["walkMaxEntries"].jsNum, maxMs: q["walkSeconds"].jsNum * 1000)
      beat(stepMs)
      measured["walk"] = w["ms"]
      var state = !left.isEmpty ? "kept, still in use" : o.keepTmp ? "kept (--keep-tmp)" : w["files"].truthy || w["atLeast"].truthy ? "kept" : "removed"
      if state == "removed" {
        do { try FileManager.default.removeItem(atPath: tmp) } catch { state = "kept, could not remove (\(codeOf(error) ?? brief(error)))" }
      }
      for (k, v) in [("tmpLeftMB", w["mb"]), ("tmpFiles", w["files"]), ("tmpAtLeast", w["atLeast"]), ("tmpState", JSON.string(state)), ("tmpPath", JSON.string(tmp))] { stats[k] = v }
    }
    let after = [Measure.du(cwd, q["duSeconds"].jsNum)] + watch.map { Measure.du($0.dir, q["duSeconds"].jsNum) }
    beat(stepMs)
    measured["duAfter"] = after[0]["ms"]
    func grew(_ i: Int) -> JSON {
      before[i]["mb"].isNull || after[i]["mb"].isNull ? .null : .number(jsRound((after[i]["mb"].jsNum - before[i]["mb"].jsNum) * 10) / 10)
    }
    stats["cwdGrewMB"] = grew(0)
    if !watch.isEmpty { stats["watchGrew"] = JSON(watch.enumerated().map { ($0.element.name, grew($0.offset + 1)) }) }
    stats["measureMs"] = measured
    job["started_at"] = .number(start)
    let runId = guarded { () throws -> Int in
      try db.tx {
        let n = try Store.record(db, job, stats)
        try db.prepare("DELETE FROM jobs WHERE id = ?").run(.number(id))
        return n
      }
    }
    Store.wake(db.dir)
    var freeGB: JSON = .null
    if let f = Env.get("HEADROOM_FAKE_READING") { freeGB = (try? fakeFreeGB(f)) ?? .null } else { freeGB = Read.readDisk()?["freeGB"] ?? .null }
    var instantOthers: JSON = .null
    if stats["instantFail"].truthy, let list = try? Store.instantFails(db, job["project"], nowMs() - q["instantFailWindowMinutes"].jsNum * 60000) {
      instantOthers = .array(list.filter { x in x["id"].asInt != runId && !(job["session"].truthy && x["session"] == job["session"]) })
    }
    var row = stats
    row["type"] = .string(o.type.name)
    row["waitedS"] = .number((start - job["arrived_at"].jsNum) / 1000)
    row["instantOthers"] = instantOthers
    for l in Report.endLines(row, ["freeGB": freeGB, "limits": limits]) { (l.hasPrefix("headroom: attention") ? warn : note)(l) }
    Tell.job(db, job, "finished", Tell.finishedLine(job, row))
    Tell.disown(db.dir, job)
    if let e = recordError {
      leave()
      warn("headroom: could not record the run: \(brief(e)) (Headroom's own problem; the command's output and exit code are unaffected)")
    }
    return code
  }
}
