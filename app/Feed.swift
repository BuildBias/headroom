import Foundation

final class Feed {
  typealias Answer = (Data?) -> Void

  static let LONGEST = 60.0
  static let MISSED = 3.0
  static let PANEL_S = 4.0

  let program: () -> String?, heard: (Data, Bool, [String: Any]) -> Void, lost: () -> Void
  private let queue = DispatchQueue(label: "headroom.feed")
  private var source: DispatchSourceRead?, fd: Int32 = -1, inbox = Data(), rest = Data()
  private var pause = 0.0, since = 0.0, every = 5.0, isPanel = false, isStopped = false, count = 0
  private var asked: [Int: Answer] = [:], alarm: DispatchWorkItem?

  init(program: @escaping () -> String?, heard: @escaping (Data, Bool, [String: Any]) -> Void, lost: @escaping () -> Void) {
    (self.program, self.heard, self.lost) = (program, heard, lost)
  }

  static var uptime: Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

  func start() { queue.async { self.isStopped = false; self.pause = 0; self.reach() } }

  func stop() { queue.async { self.isStopped = true; self.alarm?.cancel(); self.cut() } }

  func watch(panel: Bool) {
    queue.async {
      if panel == self.isPanel { return }
      self.isPanel = panel
      self.send(["ask": "watch", "panel": panel])
    }
  }

  func ask(_ question: [String: Any], _ answer: @escaping Answer) {
    queue.async {
      if self.fd < 0 { return DispatchQueue.main.async { answer(nil) } }
      self.count += 1
      self.asked[self.count] = answer
      self.send(question.merging(["ask": "look", "to": self.count]) { $1 })
    }
  }

  private func reach() {
    if isStopped || fd >= 0 { return }
    if alarm == nil { arm() }
    guard let path = address(), let new = connected(path) else { return again() }
    (fd, since, inbox, rest) = (new, Feed.uptime, Data(), Data())
    let s = DispatchSource.makeReadSource(fileDescriptor: new, queue: queue)
    s.setEventHandler { [weak self] in self?.read() }
    s.setCancelHandler { close(new) }
    source = s
    s.activate()
    if alarm == nil { arm() }
    send(["ask": "watch", "panel": isPanel])
  }

  private func again() {
    pause = min(Feed.LONGEST, max(1, pause * 2))
    queue.asyncAfter(deadline: .now() + pause) { [weak self] in self?.reach() }
  }

  private func address() -> String? {
    guard let bin = program() else { return nil }
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: bin)
    p.arguments = ["keep", "--address"]
    p.currentDirectoryURL = URL(fileURLWithPath: "/")
    p.standardInput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    p.standardOutput = out
    guard (try? p.run()) != nil else { return nil }
    let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .newlines)
    p.waitUntilExit()
    return p.terminationStatus == 0 && text.hasPrefix("/") ? text : nil
  }

  private func connected(_ path: String) -> Int32? {
    var a = sockaddr_un()
    a.sun_family = sa_family_t(AF_UNIX)
    let new = socket(AF_UNIX, SOCK_STREAM, 0)
    if new < 0 { return nil }
    var on: Int32 = 1
    _ = fcntl(new, F_SETFD, FD_CLOEXEC)
    _ = fcntl(new, F_SETFL, O_NONBLOCK)
    setsockopt(new, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
    let fits = path.utf8.count < MemoryLayout.size(ofValue: a.sun_path)
    withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: path.utf8.prefix($0.count - 1)) }
    let size = socklen_t(MemoryLayout<sockaddr_un>.size)
    if fits && withUnsafePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(new, $0, size) } }) == 0 { return new }
    close(new)
    return nil
  }

  private func send(_ m: [String: Any]) {
    guard fd >= 0, let d = try? JSONSerialization.data(withJSONObject: m.merging(["v": 2]) { $1 }) else { return }
    rest += d + [10]
    flush()
  }

  private func flush() {
    while fd >= 0, !rest.isEmpty {
      let n = rest.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
      if n > 0 { rest = Data(rest.dropFirst(n)); continue }
      if errno == EINTR { continue }
      if errno == EAGAIN { queue.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.flush() } } else { closed() }
      return
    }
  }

  private func read() {
    var part = [UInt8](repeating: 0, count: 1 << 16), isClosed = false
    while fd >= 0 {
      let n = Darwin.read(fd, &part, part.count)
      if n > 0 { inbox.append(contentsOf: part[0..<n]); continue }
      isClosed = n == 0 || errno != EAGAIN && errno != EINTR
      break
    }
    while let end = inbox.firstIndex(of: 10) {
      let line = Data(inbox[inbox.startIndex..<end])
      inbox = Data(inbox[inbox.index(after: end)...])
      take(line)
    }
    if isClosed { closed() }
  }

  private func take(_ line: Data) {
    guard let m = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], let tell = m["tell"] as? String else { return }
    if tell == "icon" || tell == "panel" {
      if let s = (((m["limits"] as? [String: Any])?["queue"] as? [String: Any])?["pollSeconds"] as? NSNumber)?.doubleValue, s > 0 { every = s }
      arm()
      DispatchQueue.main.async { self.heard(line, tell == "panel", m) }
    } else if let n = (m["to"] as? NSNumber)?.intValue, let answer = asked.removeValue(forKey: n) {
      let v = tell == "answer" ? m["v"].flatMap { try? JSONSerialization.data(withJSONObject: $0, options: .fragmentsAllowed) } : nil
      DispatchQueue.main.async { answer(v) }
    }
  }

  private var patience: Double { Feed.MISSED * max(every, Feed.PANEL_S) }

  private func arm(_ seconds: Double? = nil) {
    alarm?.cancel()
    let w = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.alarm = nil
      DispatchQueue.main.async { self.lost() }
      if self.fd < 0 { return }
      let left = self.since + self.patience - Feed.uptime
      if left > 0 { self.arm(left) } else { self.closed() }
    }
    alarm = w
    queue.asyncAfter(deadline: .now() + (seconds ?? patience), execute: w)
  }

  private func cut() {
    source?.cancel()
    (source, fd) = (nil, -1)
    let left = asked.values
    asked = [:]
    DispatchQueue.main.async { left.forEach { $0(nil) } }
  }

  private func closed() {
    if Feed.uptime - since >= Feed.LONGEST { pause = 0 }
    cut()
    if !isStopped { again() }
  }
}
