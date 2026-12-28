import Foundation

func dataRe(_ source: String, _ flags: String = "") -> JSRegExp { try! JSRegExp(source, flags) }

public struct LoadedSession {
  public var sid: String
  public var records: [JSON]
  public var events: [JSON]
  public var file: JSON
  public var ppids: [Double]
  public var title: JSON = .null
  public var subs: [(String, JSON)] = []

  public init(sid: String, records: [JSON] = [], events: [JSON] = [], file: JSON = .null, ppids: [Double] = [], title: JSON = .null, subs: [(String, JSON)] = []) {
    self.sid = sid
    self.records = records
    self.events = events
    self.file = file
    self.ppids = ppids
    self.title = title
    self.subs = subs
  }

  func sub(_ id: String) -> JSON? { subs.first { $0.0 == id }?.1 }
}

public enum Sessions {
  public static let EVENTS_DIR = "events"
  public static let SESSIONS_DIR = "sessions"
  public static let TITLE_LEN = 60
  public static let SUB_RECENT_MS: Double = 600000
  public static let QUIET_S: Double = 180
  public static let STALE_S: Double = 15
  static let KEEP_MS: Double = 86400000
  static let ENDED_GRACE_MS: Double = 60000
  static let FILE = dataRe("^[A-Za-z0-9_-]{1,64}$")
  static let AGENT_FILE = dataRe("^agent-([A-Za-z0-9_-]{1,80})\\.jsonl$")
  static let EVENT = dataRe("^(\\d{1,12}) (\\d{1,10}) (PostToolUse|PostToolUseFailure|SubagentStart|SubagentStop|Notification|SessionEnd)\\t:((?: [a-z]=[A-Za-z0-9_.:-]{1,80})*)$")
  static let PPID = dataRe("^\\d{1,10}$")
  static let KEYS: [Character: String] = ["u": "toolUseId", "a": "agentId", "t": "agentType", "n": "notification", "d": "durationMs", "f": "failed"]
  public static let WAITING: [String: String] = ["permission_prompt": "permission", "idle_prompt": "idle", "elicitation_dialog": "input", "agent_needs_input": "input"]

  public static func projectsRoot(_ env: [String: String] = Env.current) -> String {
    Env.get("HEADROOM_CLAUDE_PROJECTS", env) ?? joinPath(Paths.home(env), ".claude", "projects")
  }

  static func readUTF8(_ p: String) -> String? {
    var st = stat()
    guard stat(p, &st) == 0, (st.st_mode & S_IFMT) != S_IFDIR else { return nil }
    return readText(p)
  }

  static func mtime(_ p: String) -> Double? {
    var st = stat()
    guard stat(p, &st) == 0 else { return nil }
    return Double(st.st_mtimespec.tv_sec) * 1000 + Double(st.st_mtimespec.tv_nsec) / 1e6
  }

  static func isDir(_ p: String) -> Bool {
    var st = stat()
    return stat(p, &st) == 0 && (st.st_mode & S_IFMT) == S_IFDIR
  }

  static func listDir(_ p: String) -> [String]? {
    try? FileManager.default.contentsOfDirectory(atPath: p)
  }

  static func collapse(_ s: String) -> String {
    var out: [UInt16] = [], inSpace = false
    for u in s.utf16 {
      if isJSSpace(u) {
        if !inSpace { out.append(32) }
        inSpace = true
      } else {
        out.append(u)
        inSpace = false
      }
    }
    return String(decoding: out, as: UTF16.self)
  }

  static func trimEnd(_ s: String) -> String {
    var u = Array(s.utf16)
    while let l = u.last, isJSSpace(l) { u.removeLast() }
    return String(decoding: u, as: UTF16.self)
  }

  static func cutChars(_ s: String, _ max: Int) -> String {
    let chars = Array(s.unicodeScalars)
    if chars.count <= max { return s }
    var v = String.UnicodeScalarView()
    v.append(contentsOf: chars.prefix(max - 1))
    return trimEnd(String(v)) + "…"
  }

  public static func cutText(_ text: String, _ max: Int) -> String? {
    let s = collapse(Notes.cleanText(text))
    return s.isEmpty ? nil : cutChars(s, max)
  }

  public static func cutText(_ text: JSON, _ max: Int) -> String? {
    cutText(text.isNull ? "" : text.jsText, max)
  }

  public static func parseEvents(_ text: String?, from: Int = 0) -> [JSON] {
    var out: [JSON] = []
    for (k, l) in (text ?? "").jsSplit("\n").enumerated() {
      guard let m = EVENT.exec(l) else { continue }
      let i = from + k
      var e: JSON = ["t": .number(Double(m[1]!)!), "ppid": .number(Double(m[2]!)!), "event": .string(m[3]!), "i": JSON(i)]
      for kv in m[4]!.jsTrim.split(separator: " ", omittingEmptySubsequences: true) {
        guard let first = kv.first, let k = KEYS[first] else { continue }
        let v = String(kv.dropFirst(2))
        e[k] = k == "durationMs" ? .number(JSON.string(v).jsNum) : k == "failed" ? .bool(v == "1") : .string(v)
      }
      out.append(e)
    }
    return out
  }

  public static func parseSession(_ text: String?) -> JSON {
    let line = (text ?? "").jsSplit("\n")[0]
    let parts = line.jsSplit("\t")
    let ppid = parts[0], transcript = parts.count > 1 ? parts[1] : ""
    guard PPID.test(ppid), !transcript.isEmpty else { return .null }
    let cwd = parts.count > 2 ? parts[2] : ""
    return ["ppid": .number(Double(ppid)!), "transcript": .string(Now.decode(transcript)), "cwd": cwd.isEmpty ? .null : .string(Now.decode(cwd))]
  }

  static func small(_ file: String, _ max: Int = 65536) -> String? {
    let fd = open(file, O_RDONLY)
    if fd < 0 { return nil }
    defer { close(fd) }
    var st = stat()
    guard fstat(fd, &st) == 0 else { return nil }
    let n = Int(st.st_size)
    if n > max { return nil }
    if (st.st_mode & S_IFMT) == S_IFDIR { return nil }
    var buf = [UInt8](repeating: 0, count: n)
    var got = 0
    while got < n {
      let k = buf.withUnsafeMutableBytes { read(fd, $0.baseAddress! + got, n - got) }
      if k <= 0 { break }
      got += k
    }
    return String(decoding: buf.prefix(got), as: UTF8.self)
  }

  static func json(_ file: String) -> JSON? {
    guard let t = small(file), let v = try? JSON.parse(t), v.isObject else { return nil }
    return v
  }

  static func str(_ v: JSON, _ max: Int) -> JSON {
    guard case .string(let s) = v else { return .null }
    return JSON(cutText(s, max))
  }

  public final class Memory {
    struct Mark: Equatable {
      let size: Int64, ino: UInt64, sec: Int, nsec: Int
      var mtimeMs: Double { Double(sec) * 1000 + Double(nsec) / 1e6 }

      init?(_ p: String) {
        var st = stat()
        guard stat(p, &st) == 0 else { return nil }
        (size, ino, sec, nsec) = (st.st_size, st.st_ino, st.st_mtimespec.tv_sec, st.st_mtimespec.tv_nsec)
      }
    }

    struct Lines { var mark: Mark, list: [JSON] = [], end: [JSON] = [], count = 0, used = 0 }

    var lines: [String: Lines] = [:], infos: [String: (mark: Mark, v: JSON)] = [:], lists: [String: (mark: Mark, ids: [(id: String, file: String)])] = [:]
    var folders: [String: String] = [:], round: Set<String> = []

    public init() {}

    func read(_ dir: String, _ name: String, grows: Bool, _ parse: (String, Int) -> [JSON]) -> (list: [JSON], mtimeMs: Double)? {
      let file = joinPath(dir, name)
      guard !Sessions.isDir(file), let mark = Mark(file) else { return nil }
      round.insert(file)
      var k = lines[file] ?? Lines(mark: mark)
      if lines[file] == nil || k.mark != mark {
        if !grows || k.mark.ino != mark.ino || mark.size < k.used { k = Lines(mark: mark) }
        guard let h = FileHandle(forReadingAtPath: file) else { return nil }
        defer { try? h.close() }
        try? h.seek(toOffset: UInt64(k.used))
        let part = [UInt8]((try? h.readToEnd()) ?? Data()), whole = part.lastIndex(of: 10).map { $0 + 1 } ?? 0
        func named(_ bytes: ArraySlice<UInt8>) -> [JSON] {
          parse(String(decoding: bytes, as: UTF8.self), k.count).map { r in
            var x = r
            x["sid"] = .string(name)
            return x
          }
        }
        k.list += named(part[..<whole])
        k.count += part[..<whole].count { $0 == 10 }
        k.end = named(part[whole...])
        k.used += whole
        k.mark = mark
        lines[file] = k
      }
      return (k.end.isEmpty ? k.list : k.list + k.end, mark.mtimeMs)
    }

    func info(_ file: String) -> JSON? {
      guard let mark = Mark(file) else { return nil }
      round.insert(file)
      if let hit = infos[file], hit.mark == mark { return hit.v }
      let v = Sessions.json(file) ?? .null
      infos[file] = (mark, v)
      return v
    }

    func agentFiles(_ dir: String) -> [(id: String, file: String)] {
      guard let mark = Mark(dir) else { return [] }
      round.insert(dir)
      if let hit = lists[dir], hit.mark == mark { return hit.ids }
      let ids = (Sessions.listDir(dir) ?? []).compactMap { n in AGENT_FILE.exec(n)?[1].map { (id: $0, file: joinPath(dir, n)) } }
      lists[dir] = (mark, ids)
      return ids
    }

    func folder(_ sid: String, _ transcript: JSON, _ root: String) -> String? {
      if let known = folders[sid], Sessions.isDir(known) { return known }
      folders[sid] = Sessions.folderOf(sid, transcript, root)
      return folders[sid]
    }

    func forget() {
      lines = lines.filter { round.contains($0.key) }
      infos = infos.filter { round.contains($0.key) }
      lists = lists.filter { round.contains($0.key) }
      let sids = Set(lines.keys.map(basename))
      folders = folders.filter { sids.contains($0.key) }
      round = []
    }
  }

  public static func folderOf(_ sid: String, _ transcript: JSON, _ root: String) -> String? {
    if let t = transcript.asString, basename(t) == "\(sid).jsonl", t.hasPrefix(root + "/"), case let f = t.jsSlice(0, -6), isDir(f) { return f }
    return listDir(root)?.lazy.map { joinPath(root, $0, sid) }.first(where: isDir)
  }

  static func readFiles(_ folder: String?, _ wanted: Set<String>, _ now: Double, _ memory: Memory) -> (title: JSON, subs: [(String, JSON)]) {
    guard let folder else { return (.null, []) }
    let title = str(memory.info(joinPath(folder, "custom-title.json"))?["customTitle"] ?? .null, TITLE_LEN)
    let sub = joinPath(folder, "subagents")
    var subs: [(String, JSON)] = []
    for (id, file) in memory.agentFiles(sub) {
      guard let m = mtime(file), !(now - m > SUB_RECENT_MS && !wanted.contains(id)) else { continue }
      let metaFile = joinPath(sub, "agent-\(id).meta.json"), meta = memory.info(metaFile) ?? .null
      subs.append((id, [
        "mtimeMs": .number(m), "startMs": JSON(memory.infos[metaFile]?.mark.mtimeMs), "file": .string(file), "finished": .bool(meta["finished"] == .bool(true)),
        "description": str(meta["description"], 80), "agentType": str(meta["agentType"], 40), "model": str(meta["model"], 40), "effort": str(meta["effort"], 20),
      ]))
    }
    return (title, subs)
  }

  struct Told {
    var records: [JSON] = [], events: [JSON] = [], file: JSON = .null, files: [(path: String, mtimeMs: Double)] = []
    var ppids: [Double] {
      var out: [Double] = [], seen = Set<Double>()
      for p in records.map({ $0["ppid"].jsNum }) + events.map({ $0["ppid"].jsNum }) + (file.isNull ? [] : [file["ppid"].jsNum]) where seen.insert(p).inserted { out.append(p) }
      return out
    }
  }

  static func told(_ stateDir: String, _ memory: Memory) -> [(sid: String, told: Told)] {
    var out: [(sid: String, told: Told)] = [], at: [String: Int] = [:]
    func each(_ dir: String, _ parse: (String, Int) -> [JSON], _ put: (inout Told, [JSON]) -> Void) {
      for f in listDir(joinPath(stateDir, dir)) ?? [] where FILE.test(f) {
        guard let r = memory.read(joinPath(stateDir, dir), f, grows: dir != SESSIONS_DIR, parse) else { continue }
        if at[f] == nil { at[f] = out.count; out.append((f, Told())) }
        put(&out[at[f]!].told, r.list)
        out[at[f]!].told.files.append((joinPath(stateDir, dir, f), r.mtimeMs))
      }
    }
    each(Now.NOW_DIR, { Now.parseNames($0, from: $1) }) { $0.records = $1 }
    each(EVENTS_DIR, { parseEvents($0, from: $1) }) { $0.events = $1 }
    each(SESSIONS_DIR, { t, n in n > 0 || t.isEmpty ? [] : [parseSession(t)].filter { !$0.isNull } }) { $0.file = $1.first ?? .null }
    return out
  }

  public static func loadSessions(_ stateDir: String, live: (Double) -> Bool = { _ in true }, root: String? = nil, now: Double = nowMs(), memory: Memory = Memory()) -> [LoadedSession] {
    let root = root ?? projectsRoot()
    return told(stateDir, memory).map { sid, t in
      var s = LoadedSession(sid: sid, records: t.records, events: t.events, file: t.file, ppids: t.ppids)
      if s.ppids.contains(where: live) {
        let wanted = Set((t.records.map { $0["agentId"] } + t.events.map { $0["agentId"] }).filter(\.truthy).map(\.jsText))
        (s.title, s.subs) = readFiles(memory.folder(sid, t.file["transcript"], root), wanted, now, memory)
      }
      return s
    }
  }

  static func after(_ x: JSON, _ y: JSON) -> Bool {
    let xt = x["t"].jsNum, yt = y["t"].jsNum
    return xt > yt || (xt == yt && x["i"].or(0).jsNum > y["i"].or(0).jsNum)
  }

  static func put(_ o: inout JSONObject, _ k: String, _ v: JSON) { o[k] = v }

  public static func facts(_ s: LoadedSession, _ nowMs: Double = nowMs()) -> JSON {
    let atS = nowMs / 1000
    let ev = s.events
    let last = ev.last
    let lastRec = s.records.last
    let ended = last != nil && last!["event"].asString == "SessionEnd" && (lastRec == nil || lastRec!["t"].jsNum <= last!["t"].jsNum)
    var ends = JSONObject()
    for e in ev {
      let k = e["event"].asString
      if (k == "PostToolUse" || k == "PostToolUseFailure") && e["toolUseId"].truthy { ends[e["toolUseId"].jsText] = e }
    }
    var started = JSONObject(), startedOrder: [String] = [], stopped = JSONObject()
    for e in ev {
      let id = e["agentId"]
      if e["event"].asString == "SubagentStart" && id.truthy {
        if !started.has(id.jsText) { startedOrder.append(id.jsText) }
        started[id.jsText] = e
      }
      if e["event"].asString == "SubagentStop" && id.truthy { stopped[id.jsText] = true }
    }
    var waiting: JSON = .null
    if let ni = ev.lastIndex(where: { $0["event"].asString == "Notification" && WAITING[$0["notification"].jsText] != nil && $0["notification"].isString }), !ended {
      let note = ev[ni]
      let later = ev.enumerated().contains { $0.offset != ni && after($0.element, note) } || s.records.contains { $0["t"].jsNum > note["t"].jsNum }
      if !later {
        waiting = ["kind": .string(WAITING[note["notification"].jsText]!), "ageS": .number(max(0, jsRound(atS - note["t"].jsNum)))]
      }
    }
    let idleSince = ev.filter { $0["event"].asString == "Notification" && $0["notification"].asString == "idle_prompt" }.map { $0["t"] }
    var subs: [JSON] = []
    var subFiles = JSONObject()
    for (id, f) in s.subs { subFiles[id] = f }
    if !ended {
      var ids: [String] = []
      for id in startedOrder where !stopped.has(id) && !ids.contains(id) { ids.append(id) }
      for (id, f) in s.subs where !stopped.has(id) && nowMs - f["mtimeMs"].jsNum <= SUB_RECENT_MS && !ids.contains(id) { ids.append(id) }
      for id in ids { subs.append(subFacts(id, s.sub(id), started[id], nowMs)) }
      subs = jsSort(subs) { a, b in
        let d = a["startedS"].or(0).jsNum - b["startedS"].or(0).jsNum
        return d != 0 && !d.isNaN ? d : localeCompare(a["id"].jsText, b["id"].jsText)
      }
    }
    let times = s.records.map { $0["t"].jsNum } + ev.map { $0["t"].jsNum }
    let cwd = s.file["cwd"]
    let project: JSON = cwd.truthy ? (basename(cwd.jsText).isEmpty ? .null : .string(basename(cwd.jsText))) : .null
    var startedSorted = JSONObject()
    for id in startedOrder { startedSorted[id] = started[id] }
    return [
      "sid": .string(s.sid), "ppids": JSON(s.ppids), "records": .array(s.records), "title": s.title, "project": project, "ended": .bool(ended), "waiting": waiting,
      "subagents": .array(subs), "ends": .object(ends), "stopped": .object(stopped), "idleSince": .array(idleSince),
      "firstEventT": ev.isEmpty ? .null : ev[0]["t"], "lastT": times.isEmpty ? .null : .number(times.max()!),
      "subFiles": .object(subFiles), "starts": .object(startedSorted), "now": .number(nowMs),
    ]
  }

  public static func subFacts(_ f: JSON, _ id: String) -> JSON {
    let file = f["subFiles"][id], start = f["starts"][id]
    return subFacts(id, file.isNull ? JSON?.none : file, start.isNull ? JSON?.none : start, f["now"].isNull ? nowMs() : f["now"].jsNum)
  }

  static func subFacts(_ id: String, _ f: JSON?, _ start: JSON?, _ nowMs: Double) -> JSON {
    let startMs: Double? = start.map { $0["t"].jsNum * 1000 } ?? f?["startMs"].asDouble
    let fm = f?["mtimeMs"].asDouble
    func pick(_ k: String) -> JSON { f?[k] ?? .null }
    return [
      "id": .string(id), "description": pick("description"), "agentType": pick("agentType").or(start?["agentType"] ?? .null), "model": pick("model"), "effort": pick("effort"),
      "lastActiveS": fm.map { .number(max(0, jsRound((nowMs - $0) / 1000))) } ?? .null, "startedS": startMs.map { .number(jsRound($0 / 1000)) } ?? .null,
    ]
  }

  public static func stale(_ rec: JSON, _ f: JSON, _ records: [JSON], _ atS: Double) -> Bool {
    if atS - rec["t"].jsNum <= STALE_S { return false }
    if f["ended"].truthy { return true }
    if rec["agentId"].truthy && f["stopped"].has(rec["agentId"].jsText) { return true }
    if f["idleSince"].array.contains(where: { $0.jsNum > rec["t"].jsNum }) { return true }
    return records.contains { r in
      r != rec && r["u"].truthy && r["agentId"] == rec["agentId"] && after(r, rec) && f["ends"].has(r["u"].jsText)
    }
  }

  @discardableResult
  public static func pruneSessions(_ stateDir: String, _ live: (Double) -> Bool, _ now: Double = nowMs(), memory: Memory = Memory()) throws -> Int {
    var removed = 0
    for (_, t) in told(stateDir, memory) {
      let last = t.events.last
      let ended = last?["event"].asString == "SessionEnd" && !t.records.contains { $0["t"].jsNum > last!["t"].jsNum } && now - last!["t"].jsNum * 1000 > ENDED_GRACE_MS
      if !ended && (!t.files.allSatisfy { now - $0.mtimeMs >= KEEP_MS } || t.ppids.contains(where: live)) { continue }
      for f in t.files { unlink(f.path) }
      removed += t.files.count
    }
    return removed
  }

  public static func sessionFacts(_ stateDir: String, live: ((Double) -> Bool)? = nil, root: String? = nil, now: Double = nowMs()) -> [JSON] {
    loadSessions(stateDir, live: live ?? { _ in true }, root: root, now: now).map { facts($0, now) }
  }
}
