import Foundation

public enum Apps {
  public static let MEM_NOISE_MB = 20.0
  public static let SHOWN_W = 0.005
  static let lock = NSLock()
  nonisolated(unsafe) static var owners: [String: JSON] = [:]
  nonisolated(unsafe) static var icons: [String: [UInt8]] = [:]

  public static func owner(_ exe: String) -> JSON {
    lock.lock()
    defer { lock.unlock() }
    if let o = owners[exe] { return o }
    let parts = exe.components(separatedBy: "/")
    var o: JSON = ["key": .string(basename(exe)), "name": .string(basename(exe)), "app": .null]
    if let i = parts.lastIndex(where: { $0.hasSuffix(".app") }), i > 0 {
      let app = parts[...i].joined(separator: "/")
      let info = Bundle(path: app).map { ($0.localizedInfoDictionary ?? [:]).merging($0.infoDictionary ?? [:]) { a, _ in a } } ?? [:]
      let name = [info["CFBundleDisplayName"], info["CFBundleName"]].compactMap { $0 as? String }.first { !$0.isEmpty } ?? String(parts[i].dropLast(4))
      o = ["key": .string(app), "name": .string(name), "app": .string(app)]
    }
    owners[exe] = o
    return o
  }

  static func forget(except paths: Set<String>) {
    lock.lock()
    defer { lock.unlock() }
    if owners.count > paths.count { owners = owners.filter { paths.contains($0.key) } }
  }

  static func watt(_ w: Double?) -> JSON { w.map { .number(roundTo($0, 3)) } ?? .null }

  static func blind(_ r: JSON) -> JSON {
    let name = Procs.cut(r["name"])
    return ["key": .string("-" + name), "name": .string(name), "app": .null]
  }

  static func ownerFn(_ owner: @escaping (Double) -> JSON?) -> (JSON) -> JSON? {
    var who: [Double: JSON?] = [:]
    return { r in
      guard r["resp"].isNumber else { return blind(r) }
      let resp = r["resp"].jsNum
      if who[resp] == nil { who[resp] = .some(owner(resp)) }
      return who[resp]!
    }
  }

  static func mem(_ r: JSON) -> Double { r["footMB"].isNumber ? r["footMB"].jsNum : r["rssMB"].jsNum }

  public static func list(_ rows: [JSON], _ watts: [Double: Double], owner: @escaping (Double) -> JSON?, top: Int = Int.max, all: Bool = false) -> [JSON] {
    var order: [String] = [], by: [String: (o: JSON, w: Double, seen: Bool, mb: Double, count: Int, cpu: Double)] = [:]
    let of = ownerFn(owner)
    for r in rows {
      guard let o = of(r), let key = o["key"].asString else { continue }
      if by[key] == nil { order.append(key); by[key] = (o, 0, false, 0, 0, 0) }
      let w = watts[r["pid"].jsNum]
      by[key]!.w += w ?? 0
      by[key]!.seen = by[key]!.seen || w != nil
      by[key]!.mb += mem(r)
      by[key]!.count += 1
      by[key]!.cpu += r["pcpu"].jsNum
    }
    let used = all ? order : order.filter { k in
      let g = by[k]!
      return g.w >= SHOWN_W || (!g.seen && g.cpu > 0) || g.mb >= MEM_NOISE_MB
    }
    let sorted = used.sorted { a, b in
      let x = by[a]!, y = by[b]!
      return x.w != y.w ? x.w > y.w : x.mb != y.mb ? x.mb > y.mb : a < b
    }
    return sorted.prefix(top).map { k in
      let g = by[k]!
      return ["key": .string(k), "name": g.o["name"], "app": g.o["app"], "w": g.seen ? watt(g.w) : .null, "mb": .number(jsRound(g.mb)), "count": JSON(g.count)]
    }
  }

  public static func tree(_ rows: [JSON], _ watts: [Double: Double], key: String, owner: @escaping (Double) -> JSON?) -> JSON? {
    let of = ownerFn(owner)
    var o: JSON = .null
    let mine = rows.filter { r in
      guard let x = of(r), x["key"].asString == key else { return false }
      o = x
      return true
    }
    if mine.isEmpty { return nil }
    let pids = Set(mine.map { $0["pid"].jsNum })
    var kids: [Double: [JSON]] = [:]
    for r in mine where r["ppid"] != r["pid"] && pids.contains(r["ppid"].jsNum) { kids[r["ppid"].jsNum, default: []].append(r) }
    func w(_ r: JSON) -> Double { watts[r["pid"].jsNum] ?? -1 }
    func node(_ r: JSON) -> JSON {
      let below = (kids[r["pid"].jsNum] ?? []).sorted { w($0) != w($1) ? w($0) > w($1) : mem($0) > mem($1) }
      return ["name": .string(Procs.cut(r["name"])), "pid": r["pid"], "w": watt(watts[r["pid"].jsNum]), "mb": .number(mem(r)), "kids": .array(below.map(node))]
    }
    let roots = mine.filter { !pids.contains($0["ppid"].jsNum) || $0["ppid"] == $0["pid"] }.sorted { w($0) != w($1) ? w($0) > w($1) : mem($0) > mem($1) }
    return ["key": .string(key), "name": o["name"], "app": o["app"], "procs": .array(roots.map(node))]
  }

  public static func icon(_ app: String) -> [UInt8]? {
    lock.lock()
    defer { lock.unlock() }
    if let b = icons[app] { return b }
    guard let b = AppIcon.png(app) else { return nil }
    icons[app] = b
    return b
  }
}
