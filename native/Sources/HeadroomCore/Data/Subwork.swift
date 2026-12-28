import Foundation

public enum Subwork {
  public static let SUB_ID = dataRe("^[a-z0-9]{6,40}$")
  public static let BRIEF_MAX = 4000
  public static let REPORT_MAX = 12000
  public static let NOTES_KEEP = 30
  public static let NOTE_MAX = 300
  public static let KEEP_ROWS = 200
  public static let HEAD_BYTES = 32768
  static let HEAD_MAX = 262144
  public static let FIRST_TAIL = 524288
  public static let CHUNK = 4194304
  public static let EVERY_MS: Double = 3000
  public static let QUIET_MS: Double = 600000
  static let HANDBACK = "SubagentHandback"

  static func dropped(_ v: UInt32) -> Bool {
    v <= 0x08 || (0x0b...0x1f).contains(v) || (0x7f...0x9f).contains(v) || v == 0x200e || v == 0x200f || (0x202a...0x202e).contains(v)
      || (0x2066...0x2069).contains(v) || v == 0x2028 || v == 0x2029
  }

  public static func tidy(_ text: JSON, _ max: Int) -> String? {
    let raw = text.isNull ? "" : text.jsText
    var out = String.UnicodeScalarView()
    var it = Array(raw.unicodeScalars)[...]
    while let u = it.popFirst() {
      if u == "\r" {
        out.append("\n")
        if it.first == "\n" { it.removeFirst() }
      } else if !dropped(u.value) {
        out.append(u)
      }
    }
    let t = String(out).jsTrim
    if t.isEmpty { return nil }
    return Sessions.cutChars(t, max)
  }

  static func texts(_ content: JSON) -> [String] {
    if case .string(let s) = content { return [s] }
    guard let a = content.asArray else { return [] }
    return a.filter { $0.isObject && $0["type"].asString == "text" && $0["text"].isString }.map { $0["text"].jsText }
  }

  static func lines(_ buf: [UInt8], _ from: Int = 0) -> (list: [String], used: Int) {
    var out: [String] = []
    var at = from
    while let nl = buf[at...].firstIndex(of: 10) {
      out.append(String(decoding: buf[at..<nl], as: UTF8.self))
      at = nl + 1
    }
    return (out, at)
  }

  static func parse(_ line: String) -> JSON? {
    guard let v = try? JSON.parse(line), v.isObject else { return nil }
    return v
  }

  public static func briefOf(_ list: [String]) -> String? {
    for l in list {
      guard let o = parse(l), o["type"].asString == "user", !o["isMeta"].truthy else { continue }
      let t = texts(o["message"]["content"]).joined(separator: "\n\n")
      if !t.jsTrim.isEmpty { return tidy(.string(t), BRIEF_MAX) }
    }
    return nil
  }

  struct Acc {
    var brief: String?
    var notes: [String]
    var last: String?
    var handback: String?
    var report: String?
    var done: Bool
  }

  static func fold(_ acc: inout Acc, _ list: [String]) {
    for l in list {
      guard let o = parse(l), o["type"].asString == "assistant" else { continue }
      let msg = o["message"]
      guard msg.isObject || msg.isArray else { continue }
      let c = msg["content"]
      for t in texts(c) {
        guard let note = Sessions.cutText(t, NOTE_MAX) else { continue }
        acc.notes.append(note)
        acc.last = t
      }
      guard let blocks = c.asArray else { continue }
      for b in blocks where b.truthy && b["type"].asString == "tool_use" && b["name"].asString == HANDBACK {
        if let m = b["input"]["message"].asString, !m.jsTrim.isEmpty { acc.handback = m }
      }
    }
    if acc.notes.count > NOTES_KEEP { acc.notes = Array(acc.notes.suffix(NOTES_KEEP)) }
  }

  static func readAt(_ fd: Int32, _ start: Int, _ n: Int) -> [UInt8] {
    var buf = [UInt8](repeating: 0, count: n)
    var got = 0
    while got < n {
      let k = buf.withUnsafeMutableBytes { pread(fd, $0.baseAddress! + got, n - got, off_t(start + got)) }
      if k <= 0 { break }
      got += k
    }
    return Array(buf.prefix(got))
  }

  public static func readWork(_ file: String, _ prev: JSON = .null) -> JSON {
    let fd = open(file, O_RDONLY)
    if fd < 0 { return .null }
    defer { close(fd) }
    var st = stat()
    guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) != S_IFDIR else { return .null }
    let size = Int(st.st_size), ino = Double(st.st_ino)
    let keep = prev.truthy && prev["ino"] == .number(ino) && Double(size) >= prev["offset"].jsNum
    var acc = Acc(
      brief: keep ? prev["brief"].asString : nil, notes: keep ? prev["notes"].array.map(\.jsText) : [], last: nil, handback: nil,
      report: keep ? prev["report"].asString : nil, done: keep ? prev["done"].truthy : false)
    var start = keep ? Int(prev["offset"].jsNum) : 0
    if !keep {
      var head = readAt(fd, 0, min(size, HEAD_BYTES))
      if !head.contains(10) && size > head.count { head = readAt(fd, 0, min(size, HEAD_MAX)) }
      acc.brief = briefOf(lines(head).list)
      start = max(0, size - FIRST_TAIL)
    }
    var jumped = !keep && start > 0
    if size - start > CHUNK {
      start = size - CHUNK
      jumped = true
    }
    let buf = readAt(fd, start, size - start)
    var from = 0
    if jumped { from = buf.firstIndex(of: 10).map { $0 + 1 } ?? buf.count }
    let (list, used) = lines(buf, from)
    fold(&acc, list)
    if let h = acc.handback {
      acc.report = tidy(.string(h), REPORT_MAX)
      acc.done = true
    } else if let l = acc.last, !acc.done {
      acc.report = tidy(.string(l), REPORT_MAX)
    }
    return [
      "brief": JSON(acc.brief), "notes": JSON(acc.notes), "report": JSON(acc.report), "done": .bool(acc.done), "offset": JSON(start + used), "ino": .number(ino),
      "size": JSON(size), "read": JSON(size - start),
    ]
  }

  static let COLS = "agent_id, session, description, agent_type, model, effort, brief, notes, report, handed, started_at, ended_at, updated_at, checked_at, byte_offset, ino, mtime"

  public static func saveWork(_ db: Database, _ rows: [JSON], _ now: Double) throws {
    let cols = COLS.components(separatedBy: ", ")
    let sql = "INSERT INTO subwork (\(COLS)) VALUES (\(cols.map { _ in "?" }.joined(separator: ", ")))\n    ON CONFLICT (agent_id) DO UPDATE SET \(cols.dropFirst().map { "\($0) = excluded.\($0)" }.joined(separator: ", "))"
    let up = try db.prepare(sql)
    try db.tx {
      for r in rows {
        let notes: JSON = r["notes"].or(.emptyArray)
        try up.run([
          r["id"], r["session"], r["description"], r["agentType"], r["model"], r["effort"], r["brief"], .string(notes.stringify()), r["report"], .number(r["done"].truthy ? 1 : 0),
          r["startedAt"], r["endedAt"], r["updatedAt"].or(.number(now)), r["checkedAt"], r["offset"].or(0), r["ino"], r["mtime"],
        ])
      }
      try db.prepare("UPDATE subwork SET ended_at = mtime WHERE ended_at IS NULL AND mtime < ?").run(.number(now - QUIET_MS))
      try db.prepare("DELETE FROM subwork WHERE agent_id NOT IN (SELECT agent_id FROM subwork ORDER BY updated_at DESC, agent_id LIMIT ?)").run(JSON(KEEP_ROWS))
    }
  }

  public final class Memory {
    var seen: [String: (mtime: JSON, checkedAt: Double, isEnded: Bool, note: JSON, count: JSON)] = [:]
    public init() {}

    static func brief(_ notes: [String]) -> (note: JSON, count: JSON) { (JSON(notes.last), JSON(notes.count)) }

    public func note(_ id: String) -> JSON { ["note": seen[id]?.note ?? .null, "notesCount": seen[id]?.count ?? 0] }
  }

  public static func collect(_ db: Database, _ sessions: [LoadedSession], _ now: Double = nowMs(), memory: Memory = Memory()) throws -> [JSON] {
    let ids = Set(sessions.flatMap { $0.subs.map(\.0) })
    memory.seen = memory.seen.filter { ids.contains($0.key) }
    let get = try db.prepare("SELECT brief, notes, report, handed, started_at AS startedAt, ended_at AS endedAt, updated_at AS updatedAt, checked_at AS checkedAt, byte_offset AS offset, ino, mtime FROM subwork WHERE agent_id = ?")
    lazy var isFull = ((try? db.prepare("SELECT COUNT(*) AS n FROM subwork").get()?["n"].jsNum) ?? 0) >= Double(KEEP_ROWS)
    var out: [JSON] = []
    for s in sessions where !s.subs.isEmpty {
      var stops: [String: Double] = [:], starts: [String: Double] = [:]
      for e in s.events {
        let id = e["agentId"]
        if e["event"].asString == "SubagentStop" && id.truthy { stops[id.jsText] = e["t"].jsNum * 1000 }
        if e["event"].asString == "SubagentStart" && id.truthy { starts[id.jsText] = e["t"].jsNum * 1000 }
      }
      for (id, f) in s.subs {
        guard SUB_ID.test(id), f["file"].truthy else { continue }
        let stopAt: Double? = stops[id] ?? (f["finished"].truthy ? f["mtimeMs"].jsNum : nil)
        func isEnded(_ done: Bool) -> Bool { stopAt != nil || done || now - f["mtimeMs"].jsNum >= QUIET_MS }
        if let k = memory.seen[id], now - k.checkedAt < EVERY_MS || k.mtime == f["mtimeMs"] && (k.isEnded || !isEnded(false)) { continue }
        let p = try get.get(.string(id)).flatMap { $0.isNull ? JSON?.none : $0 }
        func keep(_ mtime: JSON, _ ended: Bool, _ notes: [String]) {
          let b = Memory.brief(notes)
          memory.seen[id] = (mtime, now, ended, b.note, b.count)
        }
        if let p, now - p["checkedAt"].or(0).jsNum < EVERY_MS || p["mtime"] == f["mtimeMs"] && !p["endedAt"].isNull == isEnded(p["handed"].truthy) {
          keep(p["mtime"], !p["endedAt"].isNull, safeList(p["notes"]))
          continue
        }
        if p == nil, isEnded(false), isFull { keep(f["mtimeMs"], true, []); continue }
        var prev: JSON = .null
        if var x = p {
          x["notes"] = JSON(safeList(p!["notes"]))
          x["done"] = .bool(p!["handed"].truthy)
          prev = x
        }
        let changed = p == nil || p!["mtime"] != f["mtimeMs"]
        let w = changed ? readWork(f["file"].jsText, prev) : .null
        if changed && w.isNull { continue }
        let v = w.isNull ? prev : w
        let ended = isEnded(v["done"].truthy)
        keep(f["mtimeMs"], ended, v["notes"].array.compactMap(\.asString))
        let endedAt: JSON = !ended ? .null : (!changed && p != nil && !p!["endedAt"].isNull) ? p!["endedAt"] : .number(stopAt ?? f["mtimeMs"].jsNum)
        out.append([
          "id": .string(id), "session": .string(s.sid), "description": f["description"], "agentType": f["agentType"], "model": f["model"], "effort": f["effort"],
          "brief": v["brief"], "notes": v["notes"].or(.emptyArray), "report": v["report"], "done": .bool(v["done"].truthy),
          "startedAt": starts[id].map { .number($0) } ?? p?["startedAt"].nonNull ?? f["startMs"],
          "endedAt": endedAt,
          "updatedAt": changed || p == nil ? .number(now) : p!["updatedAt"], "checkedAt": .number(now), "offset": v["offset"].or(0), "ino": v["ino"], "mtime": f["mtimeMs"],
        ])
      }
    }
    return out
  }

  static func safeList(_ t: JSON) -> [String] {
    guard let v = try? JSON.parse(t.isNull ? "[]" : t.jsText), let a = v.asArray else { return [] }
    return a.compactMap(\.asString)
  }

  @discardableResult
  public static func refreshSubwork(_ db: Database, live: (Double) -> Bool = { _ in true }, now: Double = nowMs(), root: String? = nil, memory: Memory = Memory()) throws -> Int {
    let sessions = Sessions.loadSessions(db.dir, live: live, root: root, now: now)
    let rows = try collect(db, sessions, now, memory: memory)
    try saveWork(db, rows, now)
    return rows.count
  }

  public static func attachNotes(_ agentsList: [JSON], _ note: (String) -> JSON) -> [JSON] {
    agentsList.map { a in
      guard let subs = a["subagents"].asArray else { return a }
      var x = a
      x["subagents"] = .array(subs.map { s in
        var y = s
        for (k, v) in note(s["id"].jsText).entries { y[k] = v }
        return y
      })
      return x
    }
  }

  public static func subwork(_ db: Database, _ id: JSON) throws -> JSON {
    guard SUB_ID.test(id.isNull ? "" : id.jsText) else { return .null }
    guard let r = try db.prepare("""
      SELECT description, agent_type AS agentType, model, effort, brief, notes, report, started_at AS startedAt, ended_at AS endedAt
          FROM subwork WHERE agent_id = ?
      """).get(id), !r.isNull else { return .null }
    var x = r
    x["notes"] = JSON(safeList(r["notes"]))
    x["report"] = r["endedAt"].isNull ? .null : r["report"]
    return x
  }
}

fileprivate extension JSON {
  var nonNull: JSON? { isNull ? JSON?.none : self }
}
