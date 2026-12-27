import CoreGraphics
import Foundation
import ImageIO

public enum Apps {
  public static let ICON_PX = 32
  static let SAMPLE = "energy-sample.json"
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

  public static func ownerOf(_ pid: Double) -> JSON? { Native.exePath(pid_t(pid)).map(owner) }

  public static func power(_ prev: JSON, _ rows: [JSON], _ at: Double) -> [Double: Double] {
    let dt = (at - prev["at"].jsNum) / 1000
    guard prev["procs"].truthy, dt > 0, dt.isFinite else { return [:] }
    var out: [Double: Double] = [:]
    for r in rows where r["nj"].isNumber {
      let was = prev["procs"][r["pid"].jsText]
      guard was.truthy, was[0] == r["name"] else { continue }
      let d = r["nj"].jsNum - was[1].jsNum
      if d >= 0 { out[r["pid"].jsNum] = d / 1e9 / dt }
    }
    return out
  }

  public static func sample(_ dir: String?, _ rows: [JSON], _ at: Double) -> [Double: Double] {
    guard let dir else { return [:] }
    let f = joinPath(dir, SAMPLE)
    let prev = readText(f).flatMap { try? JSON.parse($0) } ?? .null
    let w = power(prev, rows, at)
    let procs = JSONObject(rows.filter { $0["nj"].isNumber }.map { r in
      (r["pid"].jsText, [r["name"], r["nj"], w[r["pid"].jsNum].map { .number(roundTo($0, 4)) } ?? .null] as JSON)
    })
    try? mkdirp(dir)
    try? writeAtomic(f, (["at": .number(at), "procs": .object(procs)] as JSON).stringify())
    return w
  }

  public static func lastWatts(_ dir: String?) -> (procs: JSON, ok: Bool) {
    guard let dir, let s = readText(joinPath(dir, SAMPLE)).flatMap({ try? JSON.parse($0) }) else { return (.null, false) }
    return (s["procs"], true)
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

  public static func treeNow(_ dir: String?, key: String) -> JSON? {
    let (procs, _) = lastWatts(dir)
    let rows = key.hasPrefix("-") ? Native.allProcs(pcpu: false).rows : Native.procList(pcpu: false).rows
    var watts: [Double: Double] = [:]
    for r in rows {
      let was = procs[r["pid"].jsText]
      if was.truthy, was[0] == r["name"], was[2].isNumber { watts[r["pid"].jsNum] = was[2].jsNum }
    }
    return tree(rows, watts, key: key, owner: ownerOf)
  }

  public static func icon(_ app: String, px: Int = ICON_PX) -> [UInt8]? {
    guard app.hasPrefix("/"), app.hasSuffix(".app"), !app.components(separatedBy: "/").contains("..") else { return nil }
    var dir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: app, isDirectory: &dir), dir.boolValue else { return nil }
    lock.lock()
    defer { lock.unlock() }
    if let b = icons[app] { return b }
    guard let b = AppKitIcon.png(app, px) else { return nil }
    icons[app] = b
    return b
  }
}

@objc private protocol AppKitCalls {
  @objc(sharedWorkspace) static func shared() -> AnyObject
  @objc(iconForFile:) func icon(_ path: String) -> AnyObject
  @objc(graphicsContextWithCGContext:flipped:) static func context(_ c: CGContext, flipped: Bool) -> AnyObject
  @objc(setCurrentContext:) static func use(_ c: AnyObject?)
  @objc(drawInRect:) func draw(_ r: CGRect)
}

enum AppKitIcon {
  private static func type(_ name: String) -> AppKitCalls.Type? { NSClassFromString(name).map { unsafeBitCast($0, to: AppKitCalls.Type.self) } }
  private static func calls(_ o: AnyObject) -> AppKitCalls { unsafeBitCast(o, to: AppKitCalls.self) }

  static func png(_ app: String, _ px: Int) -> [UInt8]? {
    guard dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_LAZY) != nil, let workspace = type("NSWorkspace"), let context = type("NSGraphicsContext"),
      let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    context.use(context.context(ctx, flipped: false))
    calls(calls(workspace.shared()).icon(app)).draw(CGRect(x: 0, y: 0, width: px, height: px))
    context.use(nil)
    let out = NSMutableData()
    guard let img = ctx.makeImage(), let to = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(to, img, nil)
    return CGImageDestinationFinalize(to) ? [UInt8](out as Data) : nil
  }
}
