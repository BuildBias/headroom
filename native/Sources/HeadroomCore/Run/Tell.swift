import Foundation

public enum Tell {
  public static let OWNED_DIR = "owned"
  static let SID_LEN = 64, AGENT_LEN = 80
  static let SCHEMA = "CREATE TABLE IF NOT EXISTS jobtold (job_id INTEGER NOT NULL, arrived_at INTEGER NOT NULL, kind TEXT NOT NULL, at INTEGER NOT NULL, PRIMARY KEY (job_id, arrived_at, kind));"
  static let PREFIX = "headroom: "
  static let odd = re("[\"\\\\\\u0000-\\u001f\\u007f\\u2028\\u2029]")
  static let unsafe = re("[\"\\\\\\u0000-\\u001f\\u007f\\u2028\\u2029]", "g")

  public struct Owner: Equatable {
    public var sid: String?
    public var agent: String?
    public var bg: Bool?
    public init(sid: String? = nil, agent: String? = nil, bg: Bool? = nil) {
      self.sid = sid
      self.agent = agent
      self.bg = bg
    }
  }

  static func isId(_ s: String, _ most: Int, _ also: String = "_-") -> Bool {
    1...most ~= s.utf8.count && s.utf8.allSatisfy { 48...57 ~= $0 || 65...90 ~= $0 & 0xDF || also.utf8.contains($0) }
  }

  public static func validSid(_ s: String?) -> String? { s.flatMap { isId($0, SID_LEN) ? $0 : nil } }

  public static func chain(_ rows: [Run.PsRow], _ from: Double) -> [(pid: Double, start: Double?)] {
    var byPid: [Double: Run.PsRow] = [:]
    for r in rows { byPid[r.pid] = r }
    var out: [(pid: Double, start: Double?)] = []
    var p = from
    while p > 1, let r = byPid[p], out.count < 64 {
      out.append((p, r.start))
      p = r.ppid
    }
    return out
  }

  public static func ownerOf(_ records: [JSON], _ chain: [(pid: Double, start: Double?)], sid: String?) -> Owner {
    var best: JSON? = nil
    for (i, link) in chain.enumerated() where i > 0 {
      let shell = chain[i - 1]
      let mine = records.filter { $0["ppid"].jsNum == link.pid && (sid == nil || $0["sid"].asString == sid) }
      if mine.isEmpty { continue }
      let by = shell.start.map { $0 / 1000 + 1 } ?? .infinity
      best = mine.filter { $0["t"].jsNum <= by }.max { a, b in a["t"].jsNum < b["t"].jsNum || (a["t"].jsNum == b["t"].jsNum && a["i"].jsNum < b["i"].jsNum) }
      break
    }
    guard let r = best else { return Owner(sid: sid) }
    return Owner(sid: sid ?? r["sid"].asString, agent: r["agentId"].asString, bg: r["bg"].asBool)
  }

  public static func records(_ dir: String, sid: String?) -> [JSON] {
    let nowDir = joinPath(dir, Now.NOW_DIR)
    let files = sid.map { [$0] } ?? (Sessions.listDir(nowDir) ?? []).filter { isId($0, SID_LEN) }
    return files.flatMap { f in
      Now.parseNames(Sessions.readUTF8(joinPath(nowDir, f))).map { r -> JSON in
        var x = r
        x["sid"] = .string(f)
        return x
      }
    }
  }

  public static func find(_ session: String?, dir: String, env: [String: String] = Env.current, rows: [Run.PsRow]? = Run.liveRows()) -> Owner {
    let sid = validSid(session) ?? validSid(Env.get("CLAUDE_CODE_SESSION_ID", env))
    guard let rows else { return Owner(sid: sid) }
    return ownerOf(records(dir, sid: sid), chain(rows, Double(getpid())), sid: sid)
  }

  static func ensure(_ db: Database) throws { try db.exec(SCHEMA) }

  public static func ownedFile(_ dir: String, _ job: JSON) -> String? {
    guard let sid = validSid(job["session"].asString), let id = job["id"].asDouble else { return nil }
    return joinPath(dir, OWNED_DIR, "\(sid).\(jsNumber(id))")
  }

  public static func told(_ job: JSON) -> Bool { job["bg"] != .number(0) && validSid(job["session"].asString) != nil }

  public static func own(_ dir: String, _ job: JSON) {
    guard told(job), let f = ownedFile(dir, job) else { return }
    try? mkdirp(joinPath(dir, OWNED_DIR))
    let start = Native.startTime(getpid()).map { jsNumber(($0 / 1000).rounded(.down)) } ?? "0"
    try? writeText(f, "\(getpid()) \(start)\n")
  }

  public static func disown(_ dir: String, _ job: JSON) {
    if let f = ownedFile(dir, job) { unlink(f) }
  }

  public static func stopped(_ dir: String, _ sid: String, _ agent: String) -> Bool {
    Sessions.parseEvents(Sessions.readUTF8(joinPath(dir, Sessions.EVENTS_DIR, sid))).contains { $0["event"].asString == "SubagentStop" && $0["agentId"].asString == agent }
  }

  public static func target(_ dir: String, _ sid: String, _ agent: String?) -> String {
    let name = agent.flatMap { isId($0, AGENT_LEN) && !stopped(dir, sid, $0) ? "\(sid)@\($0)" : nil } ?? sid
    return joinPath(dir, Idle.TELL_DIR, name)
  }

  public static func append(_ path: String, _ line: String) throws {
    try mkdirp((path as NSString).deletingLastPathComponent)
    let data = Array((line + "\n").utf8)
    while true {
      let fd = open(path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0o644)
      guard fd >= 0 else { throw Run.SysError(code: errno, message: "cannot open \(path)") }
      defer { close(fd) }
      flock(fd, LOCK_EX)
      var mine = stat(), there = stat()
      if fstat(fd, &mine) == 0, stat(path, &there) != 0 || mine.st_ino != there.st_ino { continue }
      _ = data.withUnsafeBufferPointer { write(fd, $0.baseAddress, $0.count) }
      return
    }
  }

  static func isFull(_ path: String) -> Bool {
    var s = stat()
    return stat(path, &s) == 0 && s.st_mode & S_IFMT == S_IFREG && s.st_size > 0
  }

  static func take(_ path: String) -> [String]? {
    let mine = "\(path).\(getpid())"
    guard isFull(path), rename(path, mine) == 0 else { return nil }
    let fd = open(mine, O_RDONLY | O_CLOEXEC)
    defer { close(fd) }
    flock(fd, LOCK_EX)
    var text: [UInt8] = [], part = [UInt8](repeating: 0, count: 1 << 16)
    func rest() { while case let n = read(fd, &part, part.count), n > 0 { text += part[..<n] } }
    rest()
    unlink(mine)
    rest()
    return String(decoding: text, as: UTF8.self).jsSplit("\n").filter { !$0.isEmpty }
  }

  static func safe(_ lines: [String]) -> [String] { lines.filter { $0.hasPrefix(PREFIX) && !odd.test($0) } }

  static func box(_ dir: String, _ sid: String, _ agent: String?) -> String { joinPath(dir, Idle.TELL_DIR, agent.map { "\(sid)@\($0)" } ?? sid) }

  public static func told(_ dir: String, _ sid: String, _ agent: String? = nil) -> [String] { safe(take(box(dir, sid, agent)) ?? []) }

  public static func handBack(_ dir: String, _ sid: String, _ agent: String) {
    if let lines = take(box(dir, sid, agent)), !lines.isEmpty { try? append(box(dir, sid, nil), lines.joined(separator: "\n")) }
  }

  public static func clean(_ line: String) -> String { unsafe.replace(line, "'") }

  public static func who(_ job: JSON) -> String {
    let label = job["label"].asString.map { " '\(clean($0).jsSlice(0, 60))'" } ?? ""
    return "your \(job["type"].jsText)\(label) in \(job["project"].asString ?? "?")"
  }

  @discardableResult
  public static func job(_ db: Database, _ job: JSON, _ kind: String, _ line: String, now: Double = nowMs()) -> Bool {
    guard told(job), let sid = validSid(job["session"].asString) else { return false }
    do {
      try ensure(db)
      let n = try db.prepare("INSERT OR IGNORE INTO jobtold (job_id, arrived_at, kind, at) VALUES (?, ?, ?, ?)").run(job["id"], job["arrived_at"], .string(kind), .number(now)).changes
      if n == 0 { return false }
      try db.prepare("DELETE FROM jobtold WHERE at < ?").run(.number(now - Limits.MEMORY_HISTORY["keepDays"].jsNum * 86400000))
      try append(target(db.dir, sid, job["agent"].asString), clean(line))
      return true
    } catch {
      return false
    }
  }

  public static func finishedLine(_ job: JSON, _ r: JSON) -> String {
    let exit = r["signal"].truthy ? "exit \(r["exitCode"]) (\(r["signal"]))" : "exit \(r["exitCode"])"
    return "headroom: \(who(job)) finished: \(exit), took \(Format.span(r["durationS"])), peak \(Format.size(r["peakMB"])), waited \(Format.span(r["waitedS"]))\(r["stoppedBy"].truthy ? ", stopped by \(r["stoppedBy"])" : "")"
  }
}
