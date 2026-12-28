import CryptoKit
import Foundation

public enum Wire {
  static let VERSION: Double = 2
  static let SINCE: [String: Double] = ["watch": 2, "look": 2, "hello": 2]
  static let ANSWER_MS: Double = 900
  static let START_MS: Double = 20000 - 2 * ANSWER_MS
  static let CALLS = 8

  public static func address(_ dir: String) -> String {
    let path = joinPath(dir, "keeper.sock")
    if path.utf8.count < MemoryLayout.size(ofValue: sockaddr_un().sun_path) { return path }
    var tmp = [CChar](repeating: 0, count: Int(PATH_MAX))
    confstr(_CS_DARWIN_USER_TEMP_DIR, &tmp, tmp.count)
    let real = URL(fileURLWithPath: dir).resolvingSymlinksInPath().path
    return joinPath(String(cString: tmp), "headroom-\(SHA256.hash(data: Data(real.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()).sock")
  }

  static func open(_ path: String, _ use: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Result<Int32, Run.SysError> {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    func fail() -> Result<Int32, Run.SysError> {
      let e = errno
      if fd >= 0 { close(fd) }
      return .failure(Run.SysError(code: e, message: "\(Run.errnoName(e)): \(Run.errnoText(e))"))
    }
    if fd < 0 { return fail() }
    ready(fd)
    var a = sockaddr_un()
    a.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: path.utf8.prefix($0.count - 1)) }
    let size = socklen_t(MemoryLayout<sockaddr_un>.size)
    let rc = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { use(fd, $0, size) } }
    return rc == 0 ? .success(fd) : fail()
  }

  static func ready(_ fd: Int32) {
    var on: Int32 = 1, room: Int32 = 1 << 18
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    _ = fcntl(fd, F_SETFL, O_NONBLOCK)
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
    setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &room, 4)
  }

  static func connected(_ path: String) -> Result<Int32, Run.SysError> { open(path) { connect($0, $1, $2) } }

  static func listening(_ path: String) -> Result<Int32, Run.SysError> {
    unlink(path)
    return open(path) { bind($0, $1, $2) == 0 && chmod(path, 0o600) == 0 ? listen($0, SOMAXCONN) : -1 }
  }

  static func allowed(_ path: String) -> Bool {
    let test = String(path.dropLast(4)) + "try"
    defer { unlink(test) }
    switch listening(test) {
    case .failure(let e): return e.code != EPERM
    case .success(let a):
      defer { close(a) }
      guard case .success(let b) = connected(test) else { return false }
      close(b)
      return true
    }
  }

  static func peer(_ fd: Int32) -> pid_t {
    var pid: pid_t = 0, size = socklen_t(MemoryLayout<pid_t>.size)
    return getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0 ? pid : 0
  }

  static func stopped(_ fd: Int32) -> Bool {
    let pid = peer(fd)
    var info = proc_bsdinfo()
    if pid == 0 { return false }
    let n = Int32(MemoryLayout<proc_bsdinfo>.size)
    return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, n) == n && info.pbi_status == UInt32(SSTOP)
  }

  static func bytes(_ m: JSON) -> [UInt8] { Array((m.stringify() + "\n").utf8) }

  static func state(_ kind: String, _ s: JSON) -> [UInt8] { Array("{\"tell\":\"\(kind)\",\(s.stringify().dropFirst())\n".utf8) }
}

struct Inbox {
  var bytes: [UInt8] = []

  mutating func read(_ fd: Int32) -> (lines: [JSON], closed: Bool) {
    var part = [UInt8](repeating: 0, count: 1 << 16), closed = false
    while true {
      let n = Darwin.read(fd, &part, part.count)
      if n > 0 { bytes += part[0..<n]; continue }
      closed = n == 0 || (errno != EAGAIN && errno != EINTR)
      break
    }
    var lines: [JSON] = [], from = 0
    while let end = bytes[from...].firstIndex(of: 10) {
      if let m = try? JSON.parse(String(decoding: bytes[from..<end], as: UTF8.self)) { lines.append(m) }
      from = end + 1
    }
    bytes.removeFirst(from)
    return (lines, closed)
  }
}

struct Events {
  let kq = kqueue()

  func add(_ id: UInt, _ filter: Int32, _ flags: Int32 = 0, _ what: UInt32 = 0) -> Bool {
    var e = kevent(ident: id, filter: Int16(filter), flags: UInt16(EV_ADD | flags), fflags: what, data: 0, udata: nil)
    return kevent(kq, &e, 1, nil, 0, nil) == 0
  }

  func poke() {
    var e = kevent(ident: 0, filter: Int16(EVFILT_USER), flags: 0, fflags: UInt32(NOTE_TRIGGER), data: 0, udata: nil)
    kevent(kq, &e, 1, nil, 0, nil)
  }

  func wait(_ until: Double, _ most: Int = 64) -> [kevent] {
    var out = Array<kevent>(repeating: kevent(), count: most)
    let ms = min(max(0, until - nowMs()), 1e9)
    var t = timespec(tv_sec: Int(ms / 1000), tv_nsec: Int(ms.truncatingRemainder(dividingBy: 1000) * 1e6))
    let n = until == .infinity ? kevent(kq, nil, 0, &out, Int32(most), nil) : kevent(kq, nil, 0, &out, Int32(most), &t)
    return Array(out.prefix(max(0, Int(n))))
  }
}
