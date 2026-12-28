import Foundation

public final class Link: @unchecked Sendable {
  public enum Fail: Error, CustomStringConvertible {
    case sandbox, silent, broken(String)
    public var description: String {
      switch self {
      case .sandbox: return "this sandbox does not let it reach Headroom"
      case .silent: return "no answer from Headroom"
      case .broken(let why): return why
      }
    }
  }

  enum Event { case line(JSON), closed, signal(Int32), exited, reached, failed(Fail), nothing }

  let dir: String, env: [String: String], events = Events()
  private let lock = NSLock()
  private var found: Result<Int32, Fail>?
  private var inbox = Inbox(), ready: [Event] = []
  private(set) var fd: Int32 = -1

  public init(_ env: [String: String] = Env.current) {
    self.env = env
    dir = URL(fileURLWithPath: Store.stateDir(env)).path
    _ = events.add(0, EVFILT_USER, EV_CLEAR)
  }

  deinit {
    hang()
    close(events.kq)
  }

  func signals() {
    signal(SIGPIPE, SIG_IGN)
    for (_, s) in Run.SIGNALS {
      signal(s, SIG_IGN)
      _ = events.add(UInt(s), EVFILT_SIGNAL)
    }
  }

  func hang() {
    if fd >= 0 { close(fd) }
    fd = -1
    inbox = Inbox()
  }

  var stopped: Bool { fd >= 0 && Wire.stopped(fd) }

  func call(after ms: Double = 0) {
    let (dir, env) = (dir, env)
    Thread.detachNewThread { [weak self] in
      usleep(useconds_t(ms * 1000))
      let r = Link.reach(dir, env)
      guard let self else { if case .success(let fd) = r { close(fd) }; return }
      self.lock.lock()
      self.found = r
      self.lock.unlock()
      self.events.poke()
    }
  }

  func take(_ new: Int32) {
    hang()
    fd = new
    _ = events.add(UInt(new), EVFILT_READ)
  }

  func wait(_ until: Double) -> Event {
    if ready.isEmpty {
      for e in events.wait(until) {
        switch Int32(e.filter) {
        case EVFILT_SIGNAL: ready += Array(repeating: .signal(Int32(e.ident)), count: max(1, e.data))
        case EVFILT_PROC: ready.append(.exited)
        case EVFILT_USER:
          lock.lock()
          let r = found
          found = nil
          lock.unlock()
          if case .success(let new)? = r { take(new); ready.append(.reached) }
          if case .failure(let why)? = r { ready.append(.failed(why)) }
        default:
          guard Int32(e.ident) == fd else { continue }
          let (lines, closed) = inbox.read(fd)
          ready += lines.map { .line($0) }
          if closed { hang(); ready.append(.closed) }
        }
      }
    }
    return ready.isEmpty ? .nothing : ready.removeFirst()
  }

  @discardableResult
  func send(_ message: JSON) -> Bool {
    var m = message
    m["v"] = .number(Wire.SINCE[m["ask"].jsText] ?? 1)
    var rest = Wire.bytes(m)[...]
    while fd >= 0, !rest.isEmpty {
      let n = rest.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
      if n > 0 { rest = rest.dropFirst(n); continue }
      if errno != EAGAIN && errno != EINTR || stopped { return false }
      var p = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
      poll(&p, 1, 50)
    }
    return rest.isEmpty
  }

  public func ask(_ message: JSON, within ms: Double = .infinity) throws -> JSON {
    if fd < 0 { take(try Link.reach(dir, env).get()) }
    send(message)
    var step = 1.0, calls = 0
    let until = nowMs() + ms
    while true {
      switch wait(min(until, nowMs() + step)) {
      case .line(let t):
        if t["tell"] == "fail" { throw Fail.broken(t["error"].jsText) }
        if t["tell"] != "heard" { return t }
      case .closed:
        calls += 1
        if calls > Wire.CALLS { throw Fail.silent }
        usleep(1000 << UInt32(calls))
        take(try Link.reach(dir, env, newer: Wire.SINCE[message["ask"].jsText] != nil).get())
        send(message)
      default:
        if stopped || nowMs() >= until { throw Fail.silent }
        step = min(step * 2, Wire.ANSWER_MS / 2)
      }
    }
  }

  public static func facts(_ ask: JSON = .emptyObject, within ms: Double = .infinity, _ env: [String: String] = Env.current) throws -> JSON {
    var m = ask
    m["ask"] = "facts"
    do { return try Link(env).ask(m, within: ms) } catch Fail.sandbox { return try Sight(try Store.open(Store.stateDir(env)), env: env).facts(m, nil) }
  }

  public static func look(_ ask: JSON, within ms: Double = .infinity, _ env: [String: String] = Env.current) throws -> JSON {
    var m = ask
    m["ask"] = "look"
    do { return try Link(env).ask(m, within: ms)["v"] } catch Fail.sandbox { return try Watch(try Store.open(Store.stateDir(env)), env: env).answer(m, nil).v }
  }

  public static func address(_ env: [String: String] = Env.current) throws -> String {
    let link = Link(env)
    link.take(try reach(link.dir, env, newer: true).get())
    return Wire.address(link.dir)
  }

  static func isNew(_ fd: Int32) -> Bool {
    let hello = Wire.bytes(["ask": "hello", "v": .number(Wire.VERSION)])
    var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0), one: UInt8 = 0
    guard hello.withUnsafeBytes({ write(fd, $0.baseAddress, $0.count) }) == hello.count, poll(&p, 1, Int32(Wire.START_MS)) > 0 else { return false }
    while read(fd, &one, 1) == 1 { if one == 10 { return true } }
    return false
  }

  static func reach(_ dir: String, _ env: [String: String], newer: Bool = false) -> Result<Int32, Fail> {
    let path = Wire.address(dir), until = nowMs() + Wire.START_MS
    func failed(_ e: Error) -> Result<Int32, Fail> { .failure(.broken("Headroom's state database could not be opened: \(Run.openError(e, dir))")) }
    func found() -> Result<Int32, Fail>? {
      switch Wire.connected(path) {
      case .success(let fd):
        if !newer || isNew(fd) { return .success(fd) }
        close(fd)
        return nil
      case .failure(let e): return [EPERM, EACCES].contains(e.code) ? .failure(.sandbox) : nil
      }
    }
    if let r = found() { return r }
    do { try mkdirp(dir) } catch { return failed(error) }
    let turn = Darwin.open(joinPath(dir, "keeper.turn"), O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
    if turn < 0 { return failed(Run.SysError(code: errno, message: Run.errnoText(errno))) }
    defer { close(turn) }
    var pause = 1.0, mine = false
    while nowMs() < until {
      mine = mine || flock(turn, LOCK_EX | LOCK_NB) == 0
      if let r = found() { return r }
      if mine {
        if !Wire.allowed(path) { return .failure(.sandbox) }
        switch start(env, until) {
        case "ready": if let r = found() { return r }
        case "busy": break
        case let why: return .failure(.broken(why))
        }
      }
      usleep(useconds_t(pause * 1000))
      pause = min(pause * 2, 20)
    }
    return .failure(.silent)
  }

  static func start(_ env: [String: String], _ until: Double) -> String {
    var ends: [Int32] = [0, 0]
    pipe(&ends)
    defer { close(ends[0]) }
    _ = fcntl(ends[0], F_SETFD, FD_CLOEXEC)
    let cwd = FileManager.default.currentDirectoryPath
    var own = env.filter { $0.key.hasPrefix("HEADROOM_") || ["HOME", "TMPDIR"].contains($0.key) }
    for k in ["HEADROOM_STATE", "HEADROOM_CONFIG", "HEADROOM_FAKE_READING", "HEADROOM_ROOT"] { if let p = own[k], !p.isEmpty { own[k] = Run.resolve(cwd, p) } }
    let made = Run.spawn(["/bin/sh", "-c", "\"$0\" keep &", Paths.SELF], own, keeper: ends[1])
    close(ends[1])
    guard case .success(let sh) = made else { return "could not start Headroom's keeper" }
    var text = "", part = [UInt8](repeating: 0, count: 4096), p = pollfd(fd: ends[0], events: Int16(POLLIN), revents: 0)
    while nowMs() < until {
      if poll(&p, 1, Int32(max(1, until - nowMs()))) <= 0 { continue }
      let n = read(ends[0], &part, part.count)
      if n <= 0 { break }
      text += String(decoding: part[0..<n], as: UTF8.self)
    }
    waitpid(sh.pid, nil, 0)
    return text.isEmpty ? "Headroom's keeper did not start" : text
  }
}
