import Foundation

public enum Residue {
  static let DAY: Double = 86400000
  static let NAME = dataRe("^(j\\d+-[0-9a-z]+|job-\\d+-[0-9a-z]+)$")

  static func keepS(_ limits: JSON) -> Double { limits["queue"]["tmpKeepHours"].or(24).jsNum * 3600 }

  static func lmtime(_ p: String) -> Double? {
    var st = stat()
    guard lstat(p, &st) == 0 else { return nil }
    return Double(st.st_mtimespec.tv_sec) * 1000 + Double(st.st_mtimespec.tv_nsec) / 1e6
  }

  static func walkOpts(_ limits: JSON) -> (Double, Double) {
    (limits["queue"]["walkMaxEntries"].jsNum, limits["queue"]["walkSeconds"].jsNum * 1000)
  }

  public static func keptFolders(_ db: Database, _ limits: JSON, _ now: Double = nowMs(), sized: Bool = true, env: [String: String] = Env.current) throws -> [JSON] {
    let active = Set(try db.prepare("SELECT tmp_dir FROM jobs WHERE tmp_dir IS NOT NULL").all().map { $0["tmp_dir"].jsText })
    var byPath: [String: JSON] = [:], paths: [String] = []
    let all = try db.prepare("SELECT tmp_path AS path, MAX(id) AS id FROM ledger WHERE tmp_path IS NOT NULL AND tmp_state IS NOT NULL AND tmp_state != 'removed' GROUP BY tmp_path ORDER BY id DESC").all()
    let full = try db.prepare("SELECT id, type, project, session, cmd, status, ended_at, tmp_path, pgid, left_procs FROM ledger WHERE id = ?")
    for r in all where fileExists(r["path"].jsText) {
      byPath[r["path"].jsText] = try full.get(r["id"])
      paths.append(r["path"].jsText)
    }
    for root in [Store.tmpRoot(env), Store.legacyTmpRoot(db.dir)] {
      for e in Measure.entries(root) ?? [] where e.type == UInt8(DT_DIR) && NAME.test(e.name) {
        let p = joinPath(root, e.name)
        if !paths.contains(p) { paths.append(p) }
      }
    }
    let (maxEntries, maxMs) = walkOpts(limits)
    return try paths.filter { NAME.test(basename($0)) }.map { p -> JSON in
      let w: JSON = sized ? Measure.walk(p, maxEntries: maxEntries, maxMs: maxMs) : .emptyObject
      let r = byPath[p]
      let mtime = lmtime(p)
      let since: Double? = r.flatMap { $0["ended_at"].truthy ? (parseISO($0["ended_at"].jsText) ?? .nan) : nil } ?? mtime
      let ageS: JSON = since.map { .number(jsRound((now - $0) / 1000)) } ?? .null
      var procs: [JSON] = [r?["pgid"] ?? .null]
      if let lp = r?["left_procs"], lp.truthy { procs += try JSON.parse(lp.jsText).array.map { $0["pid"] } }
      let inUse: JSON = active.contains(p) ? "its job is still running" : r != nil && procs.contains(where: Store.alive) ? "processes the job started are still alive" : .null
      let ks = keepS(limits)
      return [
        "path": .string(p), "mb": w["mb"], "files": w["files"], "atLeast": w["atLeast"], "ageS": ageS, "inUse": inUse,
        "removeInS": inUse.truthy || ageS.isNull ? .null : .number(max(0, ks - ageS.jsNum)), "keepS": .number(ks),
        "job": r.map { r in
          ["id": r["id"], "type": r["type"], "project": r["project"], "session": r["session"], "cmd": r["cmd"], "status": r["status"], "endedAt": r["ended_at"]]
        } ?? .null,
      ]
    }
  }

  @discardableResult
  public static func expire(_ db: Database, _ limits: JSON, _ now: Double = nowMs(), env: [String: String] = Env.current) throws -> [String] {
    var removed: [String] = []
    for f in try keptFolders(db, limits, now, sized: false, env: env) {
      if f["job"].isNull || f["inUse"].truthy || f["removeInS"] != 0 { continue }
      if (try? FileManager.default.removeItem(atPath: f["path"].jsText)) != nil || !fileExists(f["path"].jsText) { removed.append(f["path"].jsText) }
    }
    return removed
  }

  public static func leftByType(_ db: Database) throws -> [JSON] {
    var by: [(String, JSON)] = []
    for r in try Store.rows(db, "WHERE status IN ('done', 'lost')") {
      let project = r["project"].or("?")
      let k = "\(r["type"])\u{0}\(project)"
      let i = by.firstIndex { $0.0 == k }
      var g = i.map { by[$0].1 } ?? ["type": r["type"], "project": project, "runs": 0, "measured": []]
      g["runs"] = .number(g["runs"].jsNum + 1)
      let left = Report.leftBehind(r)
      if !left.isNull { g["measured"].append(left) }
      if let i { by[i].1 = g } else { by.append((k, g)) }
    }
    return by.map { _, g in
      let m = g["measured"].array
      return [
        "type": g["type"], "project": g["project"], "runs": g["runs"], "measuredRuns": JSON(m.count),
        "totalMB": m.isEmpty ? .null : .number(jsRound(m.reduce(0) { $0 + $1.jsNum } * 10) / 10), "typicalMB": Estimate.median(m),
      ]
    }
  }

  public static func oldTmp(_ limits: JSON, dir: String? = nil, now: Double = nowMs(), budgetMs: Double = 10000, top: Int = 10, env: [String: String] = Env.current) -> JSON {
    let dir = dir ?? Store.osTmpdir(env)
    let t0 = Measure.clock()
    var old: [JSON] = [], skipped: [String] = []
    let root = Store.tmpRoot(env)
    for e in Measure.entries(dir) ?? [] {
      if joinPath(dir, e.name) == root { continue }
      guard let m = lmtime(joinPath(dir, e.name)) else { continue }
      if now - m > DAY { old.append(["name": .string(e.name), "ageS": .number(jsRound((now - m) / 1000))]) }
    }
    var sized: [JSON] = []
    let (maxEntries, walkMs) = walkOpts(limits)
    for o in old {
      let left = budgetMs - Measure.elapsedMs(t0)
      if left <= 0 { skipped.append(o["name"].jsText); continue }
      let w = Measure.entrySize(joinPath(dir, o["name"].jsText), maxEntries: maxEntries, maxMs: min(walkMs, left))
      if w.truthy {
        var x = o
        x["mb"] = w["mb"]
        x["atLeast"] = w["atLeast"]
        sized.append(x)
      }
    }
    return [
      "dir": .string(dir), "olderThanDay": JSON(old.count), "notSized": JSON(skipped.count),
      "largest": .array(Array(jsSort(sized) { a, b in b["mb"].jsNum - a["mb"].jsNum }.prefix(top))),
    ]
  }

  static func errCode(_ e: Error) -> String {
    let ns = e as NSError
    let posix = (ns.userInfo[NSUnderlyingErrorKey] as? NSError).flatMap { $0.domain == NSPOSIXErrorDomain ? Int32($0.code) : nil }
      ?? (ns.domain == NSPOSIXErrorDomain ? Int32(ns.code) : nil)
    let names: [Int32: String] = [EACCES: "EACCES", EPERM: "EPERM", EBUSY: "EBUSY", ENOTEMPTY: "ENOTEMPTY", EROFS: "EROFS", ENOENT: "ENOENT", ENOTDIR: "ENOTDIR"]
    if let p = posix, let n = names[p] { return n }
    if ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteNoPermissionError { return "EACCES" }
    return ns.localizedDescription
  }

  public static func clean(_ db: Database, _ limits: JSON, env: [String: String] = Env.current) throws -> JSON {
    var removed: [JSON] = [], kept: [JSON] = []
    for f in try keptFolders(db, limits, env: env) {
      if f["inUse"].truthy { kept.append(f); continue }
      if f["job"].isNull && f["removeInS"].jsNum > 0 {
        var x = f
        x["inUse"] = .string("no recorded run and under \(limits["queue"]["tmpKeepHours"].or(24))h old: it may belong to a Headroom run with another state folder")
        kept.append(x)
        continue
      }
      do {
        if fileExists(f["path"].jsText) || isLink(f["path"].jsText) { try FileManager.default.removeItem(atPath: f["path"].jsText) }
        removed.append(f)
      } catch {
        var x = f
        x["inUse"] = .string("could not remove: \(errCode(error))")
        kept.append(x)
      }
    }
    return ["removed": .array(removed), "kept": .array(kept)]
  }

  static func isLink(_ p: String) -> Bool {
    var st = stat()
    return lstat(p, &st) == 0
  }

  static func removal(_ f: JSON) -> String {
    if f["inUse"].truthy { return "kept: \(f["inUse"])" }
    if f["job"].isNull { return "not removed automatically (no recorded run); --clean-headroom-tmp removes it once it is \(Format.roughSpan(f["keepS"])) old" }
    if f["removeInS"].truthy { return "removed by a Headroom run in about \(Format.roughSpan(f["removeInS"]))" }
    return "removed by the next Headroom run"
  }

  static func folderLine(_ f: JSON) -> String {
    let j = f["job"]
    let from = j.truthy ? "from #\(j["id"]) \(j["type"]) in \(j["project"].or("?")) (\(j["status"])): \(j["cmd"].or(""))" : "no recorded run"
    return "  \(f["path"])  \(f["atLeast"].truthy ? "at least " : "")\(Format.size(f["mb"])) in \(f["files"]) files, \(Format.roughSpan(f["ageS"])) old, \(from); \(removal(f))"
  }

  public static func residueText(_ d: JSON) -> String {
    var lines = ["Headroom temp folders on disk (\(d["root"])):"]
    let kept = d["kept"].array
    lines += kept.isEmpty ? ["  none"] : kept.map(folderLine)
    lines.append("Left behind per type and project (temp leftovers + folder growth, recorded runs only):")
    let measured = d["byType"].array.filter { $0["measuredRuns"].truthy }
    lines += measured.isEmpty ? ["  no measured runs yet"] : measured.map { t in
      "  \(t["type"])  \(t["project"])  \(t["measuredRuns"]) of \(t["runs"]) runs measured, \(Format.size(t["totalMB"])) total, typical \(Format.size(t["typicalMB"]))"
    }
    let tmp = d["tmp"]
    lines.append("Largest entries directly in \(tmp["dir"]) older than 1 day (\(tmp["olderThanDay"]) such entries\(tmp["notSized"].truthy ? ", \(tmp["notSized"]) not sized: time budget used up" : "")):")
    let largest = tmp["largest"].array
    lines += largest.isEmpty ? ["  none"] : largest.map { o in "  \(o["name"])  \(o["atLeast"].truthy ? "at least " : "")\(Format.size(o["mb"])), \(Format.roughSpan(o["ageS"])) old" }
    lines.append("Headroom deletes nothing here except its own temp folders: when its runs leave them empty, after queue.tmpKeepHours otherwise, or at once with --clean-headroom-tmp.")
    return lines.joined(separator: "\n")
  }

  public static func cleanText(_ c: JSON) -> String {
    let removed = c["removed"].array, kept = c["kept"].array
    var lines = removed.map { "removed \($0["path"]) (\(Format.size($0["mb"])), \($0["files"]) files)" } + kept.map { "kept \($0["path"]): \($0["inUse"])" }
    if removed.isEmpty && kept.isEmpty { lines.append("no Headroom temp folders to remove") }
    return lines.joined(separator: "\n")
  }
}
