import Foundation

public final class Serve: @unchecked Sendable {
  struct Conn {
    let fd: Int32
    var inbox = Inbox(), out: [UInt8] = [], state: [UInt8] = []
  }

  let dir: String, path: String, listener: Int32, program: String, events = Events()
  let db: Database, sight: Sight
  let storing = DispatchQueue(label: "store"), looking = DispatchQueue(label: "look"), watching = DispatchQueue(label: "watch"), tidying = DispatchQueue(label: "tidy")
  let lock = NSLock()
  var done: [() -> Void] = []
  var watch: Watch?
  var keeper: Keeper, promises = Promises(), watchers = Watchers(), conns: [Int: Conn] = [:], count = 0
  var wants = false, fresh = false, isLooking = false, isTidying = false, isOld = false, asked = 0
  var leftAt = 0.0, lookedAt = 0.0, tickAt = 0.0, wokeAt = 0.0, retry = (at: 0.0, wait: 0.0)
  let isSlow = Serve.priority() < Serve.NORMAL, nice = Serve.nice(), programWas: String, databaseWas: String

  static let NORMAL: Int32 = 31
  static let ALONE_MS = 1000.0

  public static func priority(_ pid: pid_t = getpid()) -> Int32 {
    var info = proc_taskinfo()
    let n = Int32(MemoryLayout<proc_taskinfo>.size)
    return proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, n) == n ? info.pti_priority : NORMAL
  }

  static func nice(_ pid: pid_t = getpid()) -> Int32 { getpriority(PRIO_PROCESS, id_t(pid)) }

  static func mark(_ file: String) -> String {
    var s = stat()
    return stat(file, &s) == 0 ? "\(s.st_dev) \(s.st_ino) \(s.st_size) \(s.st_mtimespec.tv_sec).\(s.st_mtimespec.tv_nsec)" : ""
  }

  static func inode(_ file: String) -> String { mark(file).components(separatedBy: " ").prefix(2).joined(separator: " ") }

  static func changed(_ file: String) -> Double {
    var s = stat()
    return stat(file, &s) == 0 ? Double(s.st_mtimespec.tv_sec) * 1000 + Double(s.st_mtimespec.tv_nsec) / 1e6 : 0
  }

  public static func main() -> Never {
    let answer: Int32 = 3
    func say(_ s: String) { _ = Array(s.utf8).withUnsafeBytes { write(answer, $0.baseAddress, $0.count) } }
    guard fcntl(answer, F_GETFD) >= 0 else { exit(2) }
    _ = fcntl(answer, F_SETFD, FD_CLOEXEC)
    signal(SIGPIPE, SIG_IGN)
    setpriority(PRIO_DARWIN_PROCESS, 0, 0)
    chdir("/")
    var files = rlimit()
    getrlimit(RLIMIT_NOFILE, &files)
    files.rlim_cur = min(files.rlim_max, rlim_t(OPEN_MAX))
    setrlimit(RLIMIT_NOFILE, &files)
    let dir = Store.stateDir()
    let own = Darwin.open(joinPath(dir, "keeper.lock"), O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
    if own < 0 || flock(own, LOCK_EX | LOCK_NB) != 0 {
      say("busy")
      exit(0)
    }
    ftruncate(own, 0)
    _ = Array("\(getpid())\n".utf8).withUnsafeBytes { write(own, $0.baseAddress, $0.count) }
    do {
      let serve = try Serve(dir)
      say("ready")
      close(answer)
      serve.loop()
    } catch let e as Link.Fail {
      say("\(e)")
    } catch {
      say("Headroom's state database could not be opened: \(Run.openError(error, dir))")
    }
    exit(1)
  }

  init(_ dir: String) throws {
    self.dir = dir
    program = Paths.SELF
    programWas = Serve.mark(program)
    db = try Store.open(dir)
    try db.exec("PRAGMA wal_autocheckpoint = 0")
    let begun = try Book.begin(db)
    sight = Sight(try Store.open(dir))
    keeper = Keeper(missing: begun.missing, next: begun.next, limits: sight.limits)
    databaseWas = Serve.inode(joinPath(dir, "headroom.db"))
    path = Wire.address(dir)
    do { listener = try Wire.listening(path).get() } catch { throw Link.Fail.broken("Headroom's keeper could not listen: \(error)") }
    _ = events.add(0, EVFILT_USER, EV_CLEAR)
    _ = events.add(UInt(listener), EVFILT_READ)
    Store.wake(dir)
    wokeAt = Serve.changed(Store.wakeFile(dir))
    let bundle = program.range(of: ".app/").map { String(program[..<$0.lowerBound]) + ".app" }
    for file in [program, bundle, dir, Store.wakeFile(dir)].compactMap({ $0 }) {
      let fd = Darwin.open(file, O_EVTONLY | O_CLOEXEC)
      if fd >= 0 { _ = events.add(UInt(fd), EVFILT_VNODE, EV_CLEAR, UInt32(NOTE_DELETE | NOTE_RENAME | (file == dir || file == bundle ? 0 : NOTE_ATTRIB | NOTE_WRITE))) }
    }
    for row in keeper.missing where !Store.supervised(Store.asJob(row)) || !events.add(UInt(row["pid"].jsNum), EVFILT_PROC, EV_ONESHOT, NOTE_EXIT) { post { self.feed(.gone(row["id"].jsNum)) } }
  }

  func post(_ fn: @escaping () -> Void) {
    lock.lock()
    done.append(fn)
    lock.unlock()
    events.poke()
  }

  func leave() -> Never {
    unlink(path)
    exit(0)
  }

  func loop() -> Never {
    while true {
      autoreleasepool {
        for e in events.wait(next()) {
          switch Int32(e.filter) {
          case EVFILT_USER: break
          case EVFILT_PROC: for row in keeper.missing where row["pid"].jsNum == Double(e.ident) { feed(.gone(row["id"].jsNum)) }
          case EVFILT_VNODE: moved()
          case EVFILT_WRITE: flush(conn(e.ident))
          default: if Int32(e.ident) == listener { accept() } else { hear(conn(e.ident)) }
          }
        }
        lock.lock()
        let ready = done
        done = []
        lock.unlock()
        ready.forEach { $0() }
        work(nowMs())
      }
    }
  }

  func next() -> Double {
    var at = Double.infinity
    if keeper.isWaiting && !isLooking { at = min(lookedAt + poll, keeper.deadline ?? at) }
    if keeper.isRunning || !keeper.dirty.isEmpty { at = min(at, tickAt) }
    if promises.isRetry { at = min(at, retry.at) }
    if isSlow && conns.isEmpty && count > 0 && isFree { at = min(at, leftAt + Serve.ALONE_MS) }
    return min(at, watchers.next)
  }

  var isFree: Bool { promises.isEmpty && asked == 0 && !keeper.isWaiting }

  func canBetter(_ pid: pid_t) -> Bool { nice > 0 ? Serve.nice(pid) < nice : Serve.priority(pid) >= Serve.NORMAL }

  func shouldYield(_ now: Double) -> Bool {
    if !isSlow || count == 0 { return false }
    if conns.isEmpty { return now >= leftAt + Serve.ALONE_MS }
    return conns.keys.allSatisfy { watchers.who[$0] != nil } && conns.values.contains { canBetter(Wire.peer($0.fd)) }
  }

  var poll: Double { max(10, keeper.limits["queue"]["pollSeconds"].jsNum * 1000) }

  func work(_ now: Double) {
    if keeper.isWaiting && !isLooking && now >= min(lookedAt + poll, keeper.deadline ?? .infinity) { wants = true }
    if wants && !isLooking && keeper.isWaiting { look() }
    if watchers.begin(now) { see(now) }
    if keeper.isRunning || !keeper.dirty.isEmpty, now >= tickAt {
      tickAt = now + keeper.pace
      feed(.tick)
    }
    while !(promises.isRetry && now < retry.at), let batch = promises.begin() {
      if !batch.isEmpty { return store(batch) }
      saved(Saved())
    }
    if isOld && (promises.isEmpty || promises.isRetry) { leave() }
    if isFree && (shouldYield(now) || Serve.mark(program) != programWas) { leave() }
  }

  func store(_ batch: [Change]) {
    let idle = keeper.seats.isEmpty, limits = keeper.limits
    storing.async { [self] in
      let r = Result { try Book.apply(db, batch, limits: limits) }
      let woke = Serve.changed(Store.wakeFile(dir))
      post { [self] in
        wokeAt = woke
        switch r {
        case .success(let s):
          retry.wait = 0
          saved(s)
          storing.async { [self] in Book.checkpoint(db, idle: idle) }
        case .failure(let e):
          retry.wait = min(60000, max(1000, retry.wait * 2))
          retry.at = nowMs() + retry.wait
          promises.failed(batch, Run.brief(e), began: Set(keeper.seats.filter(\.began).map(\.conn))).forEach { tell($0.0, $0.1) }
        }
      }
    }
  }

  func saved(_ s: Saved) {
    promises.saved(s).forEach { tell($0.0, $0.1) }
    if !s.refused.isEmpty { feed(.refused(s.refused, taken: s.taken, top: s.top)) }
  }

  func look() {
    let jobs = keeper.jobs, seats = Set(keeper.seats.map(\.conn)), isFresh = fresh
    (wants, fresh, isLooking) = (false, false, true)
    looking.async { [self] in
      let r = Result { try sight.look(jobs, seats: seats, fresh: isFresh) }
      post { [self] in
        isLooking = false
        lookedAt = nowMs()
        switch r {
        case .success(let (look, changes)):
          changes.forEach { promises.add($0) }
          feed(.seen(look))
        case .failure(let e):
          for s in keeper.seats where s.state == "waiting" { tell(s.conn, ["tell": "fail", "error": .string(Run.brief(e))]) }
        }
      }
    }
  }

  func eyes() throws -> Watch {
    if watch == nil { watch = Watch(try Store.open(dir)) }
    return watch!
  }

  func see(_ now: Double) {
    let jobs = keeper.jobs, isPanel = watchers.isPanel
    watching.async { [self] in
      let r = Result { () -> (icon: [UInt8], panel: [UInt8], changes: [Change], result: (Double, JSON)) in
        let (icon, panel, changes) = try eyes().see(panel: isPanel, jobs)
        return (Wire.state("icon", icon), panel.map { Wire.state("panel", $0) } ?? [], changes, try eyes().quick)
      }
      post { [self] in
        watchers.end(now, every: poll, nowMs())
        guard case .success(let s) = r else { return }
        learn(s.changes, s.result)
        for (id, isPanel) in watchers.who where !isPanel || !s.panel.isEmpty {
          conns[id]?.state = isPanel ? s.panel : s.icon
          flush(id)
        }
      }
    }
  }

  func learn(_ changes: [Change], _ result: (Double, JSON)) {
    if !promises.isRetry { changes.forEach { promises.add($0) } }
    looking.async { [self] in sight.take(result.0, result.1) }
  }

  func feed(_ event: Keeper.Event) {
    let now = nowMs()
    for x in keeper.on(event, now) {
      switch x {
      case .tell(let conn, let tell): promises.hold(conn, tell)
      case .change(let c):
        promises.add(c)
        if case .tick = event { continue }
        if c.moves { watchers.changed(now) }
      case .look(let f): (wants, fresh) = (true, fresh || f)
      case .shadow(let ctx): looking.async { [self] in
        if let list = try? Shadow.shadowStep(sight.db, ctx), !list.isEmpty { post { [self] in promises.add(.shadow(list)) } }
      }
      }
    }
  }

  func moved() {
    if !fileExists(dir) || Serve.inode(joinPath(dir, "headroom.db")) != databaseWas { leave() }
    if Serve.changed(Store.wakeFile(dir)) != wokeAt {
      wants = true
      watchers.changed(nowMs())
    }
  }

  func accept() {
    if Serve.inode(joinPath(dir, "headroom.db")) != databaseWas { leave() }
    while true {
      let fd = Darwin.accept(listener, nil, nil)
      if fd < 0 { return }
      Wire.ready(fd)
      count += 1
      conns[count] = Conn(fd: fd)
      _ = events.add(UInt(fd), EVFILT_READ)
    }
  }

  func conn(_ fd: UInt) -> Int? { conns.first { $0.value.fd == Int32(fd) }?.key }

  func hear(_ id: Int?) {
    guard let id else { return }
    let (lines, closed) = conns[id]!.inbox.read(conns[id]!.fd)
    lines.forEach { heard(id, $0) }
    if !closed { return }
    close(conns[id]!.fd)
    conns[id] = nil
    leftAt = nowMs()
    watchers.leave(id)
    promises.forget(id)
    feed(.left(id))
  }

  func tell(_ id: Int, _ m: JSON) {
    send(id, Wire.bytes(m))
  }

  func send(_ id: Int, _ bytes: [UInt8]) {
    if conns[id] == nil { return }
    conns[id]!.out += bytes
    flush(id)
  }

  func flush(_ id: Int?) {
    guard let id, var c = conns[id] else { return }
    if c.out.isEmpty { (c.out, c.state) = (c.state, []) }
    if c.out.isEmpty { return }
    conns[id] = c
    let n = c.out.withUnsafeBytes { write(c.fd, $0.baseAddress, $0.count) }
    if n > 0 { conns[id]!.out.removeFirst(n) }
    if conns[id]!.out.isEmpty && !conns[id]!.state.isEmpty { return flush(id) }
    if !conns[id]!.out.isEmpty { _ = events.add(UInt(c.fd), EVFILT_WRITE, EV_ONESHOT) }
  }

  func aside<T>(_ id: Int, on queue: DispatchQueue? = nil, _ fn: @escaping () throws -> T, _ then: @escaping (T) -> Void) {
    asked += 1
    tell(id, ["tell": "heard"])
    (queue ?? looking).async { [self] in
      let r = Result { try fn() }
      post { [self] in
        asked -= 1
        guard conns[id] != nil else { return }
        switch r {
        case .success(let v): then(v)
        case .failure(let e): tell(id, ["tell": "fail", "error": .string(Run.brief(e))])
        }
      }
    }
  }

  func heard(_ id: Int, _ m: JSON) {
    if m["v"].jsNum > Wire.VERSION { isOld = true }
    if isOld { return }
    switch m["ask"].asString {
    case "run":
      aside(id) { [self] in sight.greet(m["row"], m) } _: { [self] row, notes in
        if !notes.isEmpty { tell(id, ["tell": "notes", "lines": JSON(notes)]) }
        if m["command"].truthy { promises.add(.command(m["command"])) }
        feed(.join(id, row, maxWait: m["maxWait"].asDouble))
        tidy()
      }
    case "back": feed(.back(id, m["row"]))
    case "fields": feed(.fields(id, m["fields"]))
    case "over": feed(.over(id))
    case "done": feed(.done(id, m["row"], m["stats"]))
    case "facts":
      let mine = keeper.jobs
      aside(id) { [self] in try sight.facts(m, mine) } _: { [self] in
        if $0["dead"].truthy { promises.add(.sweep) }
        tell(id, $0)
      }
    case "hello": tell(id, ["tell": "hello"])
    case "watch": watchers.watch(id, panel: m["panel"].truthy, nowMs())
    case "look":
      let mine = keeper.jobs
      aside(id, on: watching) { [self] in
        do {
          let (v, changes) = try eyes().answer(m, mine), result = try eyes().quick
          if !changes.isEmpty { post { [self] in learn(changes, result) } }
          return Wire.bytes(m["to"].isNull ? ["v": v] : ["tell": v.isNull ? "none" : "answer", "to": m["to"], "v": v])
        } catch { return Wire.bytes(["tell": "fail", "to": m["to"], "error": .string(Run.brief(error))]) }
      } _: { [self] in send(id, $0) }
    case "hint": keep(id, .hint(m))
    case "note": keep(id, .note(id, m))
    case "unnote": keep(id, .unnote(id, m["id"]))
    default: tell(id, ["tell": "fail", "error": "unknown question"])
    }
  }

  func keep(_ id: Int, _ change: Change) {
    promises.add(change)
    promises.hold(id, ["tell": "kept"])
  }

  func tidy() {
    if isTidying { return }
    isTidying = true
    let limits = keeper.limits
    tidying.async { [self] in
      if let db = try? Store.open(dir) {
        _ = try? Residue.expire(db, limits)
        db.close()
      }
      post { [self] in isTidying = false }
    }
  }
}
