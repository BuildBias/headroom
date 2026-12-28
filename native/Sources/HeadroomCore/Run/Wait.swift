import Foundation

public final class Wait {
  static let MARGIN_S = 4.0
  static let GRACE_MS = 2000.0
  static let MISSES = 100
  static let DOOR = "tell.sh"

  let dir: String, sid: String, box: String, mark: String, events = Events()
  var jobs = Set<pid_t>(), boxFd: Int32 = -1

  init(_ dir: String, _ sid: String) {
    (self.dir, self.sid) = (dir, sid)
    box = joinPath(dir, Idle.TELL_DIR, sid)
    mark = box + ".wait"
  }

  public static func lines(_ dir: String, _ sid: String, seconds: Double) -> [String] {
    let until = nowMs() + (seconds - MARGIN_S) * 1000, w = Wait(dir, sid), folder = joinPath(dir, Idle.TELL_DIR)
    for s in [SIGTERM, SIGINT, SIGHUP] {
      signal(s, SIG_IGN)
      _ = w.events.add(UInt(s), EVFILT_SIGNAL)
    }
    try? mkdirp(folder)
    let fd = open(folder, O_EVTONLY | O_CLOEXEC)
    guard fd >= 0, w.events.add(UInt(fd), EVFILT_VNODE, EV_CLEAR, UInt32(NOTE_WRITE | NOTE_DELETE | NOTE_RENAME)), w.claim() else { return [] }
    defer { if w.isMine { unlink(w.mark) } }
    return w.wait(until)
  }

  var isMine: Bool { holder == getpid() }

  var holder: pid_t? { Sessions.small(mark)?.components(separatedBy: "\n").first.flatMap { pid_t($0) } }

  func claim() -> Bool {
    func create() -> Bool {
      let fd = open(mark, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o666)
      if fd < 0 { return false }
      defer { close(fd) }
      let text = Array("\(getpid())\n".utf8)
      return text.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) } == text.count
    }
    if create() { return true }
    guard let other = holder, !(Shell.argv(Double(other)) ?? []).contains(where: { $0.contains(Wait.DOOR) }) else { return false }
    unlink(mark)
    return create()
  }

  func wait(_ until: Double) -> [String] {
    let agent = getppid()
    var isOver = agent <= 1 || !events.add(UInt(agent), EVFILT_PROC, EV_ONESHOT, NOTE_EXIT), hadJobs = false, misses = 0, quietAt = Double.infinity
    while !isOver && isMine {
      if let lines = Tell.take(box).map(Tell.safe), !lines.isEmpty { return lines }
      misses = follow() ? misses + 1 : 0
      if misses > Wait.MISSES { break }
      if misses > 0 { continue }
      let now = nowMs()
      if jobs.isEmpty { own() }
      if jobs.isEmpty && !hadJobs { break }
      hadJobs = true
      quietAt = jobs.isEmpty ? min(quietAt, now) : .infinity
      if now >= min(until, quietAt + Wait.GRACE_MS) { break }
      for e in events.wait(min(until, quietAt + Wait.GRACE_MS)) {
        switch Int32(e.filter) {
        case EVFILT_SIGNAL: isOver = true
        case EVFILT_PROC:
          jobs.remove(pid_t(e.ident))
          isOver = isOver || e.ident == UInt(agent)
        default: break
        }
      }
    }
    return []
  }

  func follow() -> Bool {
    if boxFd >= 0 { close(boxFd) }
    boxFd = open(box, O_EVTONLY | O_CLOEXEC)
    if boxFd >= 0 { _ = events.add(UInt(boxFd), EVFILT_VNODE, EV_CLEAR, UInt32(NOTE_WRITE | NOTE_EXTEND)) }
    return Tell.isFull(box)
  }

  func own() {
    let owned = joinPath(dir, Tell.OWNED_DIR)
    for f in Sessions.listDir(owned) ?? [] where f.hasPrefix(sid + ".") {
      let file = joinPath(owned, f), w = (Sessions.small(file) ?? "").components(separatedBy: "\n")[0].components(separatedBy: " ")
      if w.count == 2, let pid = pid_t(w[0]), let start = Double(w[1]), pid > 0, events.add(UInt(pid), EVFILT_PROC, EV_ONESHOT, NOTE_EXIT),
         let began = Native.startTime(pid), abs((began / 1000).rounded(.down) - start) <= 2 {
        jobs.insert(pid)
      } else {
        unlink(file)
      }
    }
  }
}
