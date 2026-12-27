import AppKit
import WebKit
import ServiceManagement
import IOKit.pwr_mgt

func findHeadroomDir() -> String {
  let fm = FileManager.default
  let env = ProcessInfo.processInfo.environment
  let home = fm.homeDirectoryForCurrentUser.path
  let has = { (dir: String) in fm.fileExists(atPath: "\(dir)/headroom.mjs") || fm.isExecutableFile(atPath: "\(dir)/bin/headroom") }
  if let dir = env["HEADROOM_DIR"], has(dir) { return dir }
  var url = Bundle.main.bundleURL.deletingLastPathComponent()
  while url.path != "/" {
    if has(url.path) { UserDefaults.standard.set(url.path, forKey: "headroomDir"); return url.path }
    url = url.deletingLastPathComponent()
  }
  for dir in pluginDirs() + ["\(home)/.headroom", "\(home)/.headroom/headroom"] where has(dir) { return dir }
  if let saved = UserDefaults.standard.string(forKey: "headroomDir"), has(saved) { return saved }
  return Bundle.main.bundleURL.deletingLastPathComponent().path
}

func findNode() -> String? {
  let fm = FileManager.default
  if let env = ProcessInfo.processInfo.environment["HEADROOM_NODE"], fm.isExecutableFile(atPath: env) { return env }
  let p = Process()
  p.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
  p.arguments = ["-lc", "command -v node"]
  let out = Pipe()
  p.standardOutput = out
  p.standardError = FileHandle.nullDevice
  p.standardInput = FileHandle.nullDevice
  if (try? p.run()) != nil {
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    let found = String(data: data, encoding: .utf8)?.split(separator: "\n").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
    if p.terminationStatus == 0, found.hasPrefix("/"), fm.isExecutableFile(atPath: found) { return found }
  }
  let nvm = "\(fm.homeDirectoryForCurrentUser.path)/.nvm/versions/node"
  let versions = ((try? fm.contentsOfDirectory(atPath: nvm)) ?? [])
    .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    .map { "\(nvm)/\($0)/bin/node" }
  return (["/opt/homebrew/bin/node", "/usr/local/bin/node"] + versions).first { fm.isExecutableFile(atPath: $0) }
}

func pluginDirs() -> [String] {
  let fm = FileManager.default
  let env = ProcessInfo.processInfo.environment
  let plugins = env["CLAUDE_CODE_PLUGIN_CACHE_DIR"].flatMap { $0.isEmpty ? nil : $0 } ?? "\(fm.homeDirectoryForCurrentUser.path)/.claude/plugins"
  let cache = "\(plugins)/cache/headroom/headroom"
  return ((try? fm.contentsOfDirectory(atPath: cache)) ?? [])
    .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    .map { "\(cache)/\($0)" }
    .filter { !fm.fileExists(atPath: "\($0)/.orphaned_at") }
}

func findBinary() -> String? {
  let fm = FileManager.default
  let home = fm.homeDirectoryForCurrentUser.path
  var list = [Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/headroom").path, "\(home)/.headroom/bin/headroom"]
  let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init) + ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "\(home)/bin"]
  list += path.map { "\($0)/headroom" }
  return list.first { !$0.isEmpty && fm.isExecutableFile(atPath: $0) }
}

if CommandLine.arguments.contains("--unregister") {
  try? SMAppService.mainApp.unregister()
  exit(0)
}

var headroomDir = findHeadroomDir()

struct BarJob: Equatable {
  var kind: String
  var heavy: Bool
  var label: String
  var elapsed: Double
  var usual: Double
  var overdue: Bool
  var quiet: Bool
}

struct BarState: Equatable {
  var bars: [Double]?
  var job: BarJob?
  var running = 0
  var queued = 0
  var stuck = 0
  var held = 0
  var needsYou = 0
  var leftover = 0
  var diskLow = false
  var lowPower = false
  var update = false

  static func kind(_ type: String) -> String {
    switch type {
    case "rust-build", "xcode", "js-build", "jvm-build", "image-build": return "build"
    case "test-file", "test-suite": return "test"
    case "browser-sweep": return "browser"
    case "bench": return "bench"
    case "install": return "install"
    default: return "other"
    }
  }
  static let heavyTypes: Set<String> = ["test-suite", "rust-build", "browser-sweep", "bench", "xcode", "js-build", "jvm-build", "image-build"]

  static func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }

  static let wrappers: Set<String> = ["time", "nohup", "command", "exec", "caffeinate"]
  static let setup: Set<String> = ["cd", "pushd", "popd", "export", "set", "unset", "source", ".", "ulimit", "umask", "true", ":"]
  static let runners: Set<String> = ["npm", "pnpm", "yarn", "bun"]
  static let scripts: Set<String> = ["run", "run-script", "exec"]
  static let launchers: Set<String> = ["npx", "bunx", "pnpx"]

  static func base(_ w: String) -> String { w.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? w }
  static func isAssign(_ w: String) -> Bool {
    guard let eq = w.firstIndex(of: "="), eq != w.startIndex else { return false }
    let name = w[..<eq]
    return name.first.map { $0.isLetter || $0 == "_" } == true && name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
  }

  static func skip(_ w: [String]) -> Int {
    var i = 0
    func flags() { while i < w.count && w[i].hasPrefix("-") { i += 1 } }
    while i < w.count {
      let t = w[i]
      if isAssign(t) { i += 1 }
      else if t == "env" || wrappers.contains(t) { i += 1; flags() }
      else if t == "nice" { i += 1; if i < w.count && w[i] == "-n" { i += 2 } else { flags() } }
      else if t == "timeout" || t == "gtimeout" { i += 1; flags(); i += 1 }
      else { break }
    }
    return i
  }

  static func segments(_ cmd: String) -> [[String]] {
    var segs: [[String]] = [], cur: [String] = [], word = "", quote: Character?
    func end() { if !word.isEmpty { cur.append(word); word = "" } }
    func cut() { end(); if !cur.isEmpty { segs.append(cur); cur = [] } }
    for ch in cmd {
      if let q = quote { if ch == q { quote = nil } else { word.append(ch) }; continue }
      if ch == "'" || ch == "\"" { quote = ch }
      else if ch == " " || ch == "\t" { end() }
      else if ch == "\n" || ch == ";" || ch == "|" || ch == "&" || ch == "(" || ch == ")" { cut() }
      else { word.append(ch) }
    }
    cut()
    return segs.map { $0.filter { !$0.hasPrefix(">") && !$0.hasPrefix("<") && !$0.hasPrefix("2>") && !$0.hasPrefix("&>") } }
  }

  static func shape(_ cmd: String) -> String? {
    for seg in segments(cmd) {
      var w = Array(seg[skip(seg)...])
      if w.count > 1 && w[0] == "node" && base(w[1]) == "headroom.mjs" { w.removeFirst(); w[0] = "headroom" }
      if w.count > 1, base(w[0]) == "headroom", w[1] == "run", let dd = w.firstIndex(of: "--") { return shape(w[(dd + 1)...].joined(separator: " ")) }
      guard let first = w.first.map(base), !first.isEmpty, !setup.contains(first) else { continue }
      let args = w.dropFirst().filter { !$0.hasPrefix("-") || ($0.hasPrefix("--") && $0.count > 2 && !$0.contains("=")) }
      guard let a = args.first else { return first }
      return runners.contains(first) && scripts.contains(a) && args.count > 1 ? "\(first) \(a) \(args[args.startIndex + 1])" : "\(first) \(a)"
    }
    return nil
  }

  static func display(_ shape: String) -> String? {
    let w = shape.split(separator: " ").map(String.init)
    guard let first = w.first else { return nil }
    if runners.contains(first), w.count > 2, scripts.contains(w[1]) { return w[2...].joined(separator: " ") }
    if launchers.contains(first), w.count > 1 { return w[1...].joined(separator: " ") }
    return shape
  }

  static func parse(_ s: [String: Any]) -> BarState {
    var st = BarState()
    let r = s["readings"] as? [String: Any] ?? [:]
    let limits = s["limits"] as? [String: Any] ?? [:]
    let light = limits["light"] as? [String: Any] ?? [:]
    let m = r["memory"] as? [String: Any] ?? [:], c = r["cpu"] as? [String: Any] ?? [:], d = r["disk"] as? [String: Any] ?? [:]
    if let free = num(m["freePercent"]), let per = num(c["perCore"]), let dfree = num(d["freeGB"]), let dtotal = num(d["totalBytes"]), dtotal > 0 {
      st.bars = [1 - free / 100, min(1, per / 2), 1 - dfree * 1e9 / dtotal].map { min(1, max(0, $0)) }
      st.diskLow = dfree < (num(light["diskFreeGB"]) ?? 15)
    }
    let bat = r["battery"] as? [String: Any] ?? [:]
    if bat["present"] as? Bool == true, let pct = num(bat["percent"]), pct < 10 {
      st.lowPower = bat["state"] as? String == "discharging" || bat["source"] as? String == "Battery Power"
    }
    let headroom = s["headroom"] as? [String: Any] ?? [:]
    var jobs: [(BarJob, Int)] = []
    var named: [String: String] = [:]
    for a in s["agents"] as? [[String: Any]] ?? [] {
      var cmds = a["commands"] as? [[String: Any]] ?? []
      for sub in a["subagents"] as? [[String: Any]] ?? [] { cmds += sub["commands"] as? [[String: Any]] ?? [] }
      for c in cmds {
        guard let h = c["headroom"] as? [String: Any], let id = h["jobId"].map({ "\($0)" }), let n = c["name"] as? String, !n.isEmpty else { continue }
        named[id] = n
      }
    }
    for (i, j) in (headroom["running"] as? [[String: Any]] ?? []).enumerated() {
      let type = j["type"] as? String ?? "other"
      let given = (j["label"] as? String).flatMap { $0.isEmpty ? nil : $0 }
      let cmd = (j["shape"] as? String).flatMap(display) ?? (j["cmd"] as? String).flatMap(shape).flatMap(display)
      let agent = j["id"].map { "\($0)" }.flatMap { named[$0] }
      let label = given ?? cmd ?? agent ?? type.replacingOccurrences(of: "-", with: " ")
      let overdue = (j["overdue"] as? Bool ?? false) && !(j["usualIsGuess"] as? Bool ?? true)
      jobs.append((BarJob(kind: kind(type), heavy: j["heavy"] as? Bool ?? heavyTypes.contains(type), label: label,
                          elapsed: num(j["elapsedS"]) ?? 0, usual: num(j["usualS"]) ?? 0, overdue: overdue,
                          quiet: (num(j["quietSeconds"]) ?? 0) > 0), i))
    }
    var plain: [(BarJob, Int)] = []
    for a in s["agents"] as? [[String: Any]] ?? [] {
      var cmds = a["commands"] as? [[String: Any]] ?? []
      for sub in a["subagents"] as? [[String: Any]] ?? [] { cmds += sub["commands"] as? [[String: Any]] ?? [] }
      for c in cmds where c["headroom"] == nil || c["headroom"] is NSNull {
        if c["loop"] as? Bool == true { continue }
        guard let n = c["name"] as? String, !n.isEmpty else { continue }
        plain.append((BarJob(kind: "other", heavy: false, label: n, elapsed: num(c["ageS"]) ?? 0, usual: 0, overdue: false, quiet: false), jobs.count + plain.count))
      }
    }
    st.running = jobs.count + plain.count
    if jobs.isEmpty { jobs = plain }
    st.job = jobs.sorted { a, b in
      if a.0.heavy != b.0.heavy { return a.0.heavy }
      if a.0.elapsed != b.0.elapsed { return a.0.elapsed > b.0.elapsed }
      return a.1 < b.1
    }.first?.0
    for w in headroom["waiting"] as? [[String: Any]] ?? [] {
      let blocked = w["blocked"] as? String ?? "queue"
      if blocked == "stuck" { st.stuck += 1 }
      else if blocked == "mac", (w["why"] as? String ?? "").lowercased().contains("battery") { st.held += 1 }
      else { st.queued += 1 }
    }
    for a in s["agents"] as? [[String: Any]] ?? [] {
      if let w = a["waiting"], !(w is NSNull) { st.needsYou += 1 }
      st.leftover += (a["idleLeft"] as? [Any])?.count ?? 0
    }
    return st
  }

  var words: String {
    guard let b = bars else { return "Headroom, not connected" }
    var out = ["Memory \(Int((b[0] * 100).rounded()))%", "CPU \(Int((b[1] * 100).rounded()))%", "disk \(Int((b[2] * 100).rounded()))% full"]
    if let j = job {
      var t = "Running \(j.label)"
      if j.heavy { t += ", heavy" }
      if j.overdue { t += ", over its usual time" } else if j.usual > 0 { t += ", \(Int(min(1, j.elapsed / j.usual) * 100))% of its usual time" }
      if j.quiet { t += ", no output" }
      out.append(t)
    }
    func add(_ n: Int, _ one: String, _ many: String) { if n > 0 { out.append(n == 1 ? one : "\(n) \(many)") } }
    add(running - 1, "1 more running", "more running")
    add(queued, "1 queued", "queued")
    add(stuck, "1 stuck", "stuck")
    add(held, "1 held for battery", "held for battery")
    add(needsYou, "1 agent needs you", "agents need you")
    add(leftover, "1 idle leftover", "idle leftovers")
    if diskLow { out.append("Disk near its floor") }
    if update { out.append("Update available") }
    return out.joined(separator: ". ")
  }
}

struct Palette {
  let dark: Bool
  static func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a)
  }
  static let kindDark: [String: UInt32] = ["build": 0xff8a00, "test": 0xb2cb52, "install": 0x49d3a1, "browser": 0x2bc4ea, "bench": 0xb995f6, "other": 0xf5f5f2]
  static let kindLight: [String: UInt32] = ["build": 0xbf5a00, "test": 0x687c00, "install": 0x00885e, "browser": 0x0079b5, "bench": 0x8059bb, "other": 0x333336]
  func kind(_ k: String) -> NSColor { Palette.hex((dark ? Palette.kindDark : Palette.kindLight)[k] ?? (dark ? 0xf5f5f2 : 0x333336)) }
  var orange: NSColor { Palette.hex(dark ? 0xff8a00 : 0xbf5a00) }
  var hazard: NSColor { Palette.hex(0xff8a00) }
  var red: NSColor { Palette.hex(0xf75d59) }
  var ink: NSColor { dark ? NSColor(white: 1, alpha: 0.85) : NSColor(white: 0, alpha: 0.85) }
  var track: NSColor { NSColor(white: 0.5, alpha: 0.35) }
  var lineTrack: NSColor { NSColor(white: 0.5, alpha: 0.3) }
  var stripeGap: NSColor { dark ? Palette.hex(0x141414) : NSColor(white: 1, alpha: 0.75) }
}

enum Icons {
  final class Scan {
    let c: [Character]
    var i = 0
    init(_ s: String) { c = Array(s) }
    func skip() { while i < c.count, c[i] == " " || c[i] == "," || c[i] == "\n" { i += 1 } }
    func command() -> Character? {
      skip()
      if i < c.count, c[i].isLetter, c[i] != "e" { i += 1; return c[i - 1] }
      return nil
    }
    func hasNumber() -> Bool { skip(); return i < c.count && (c[i].isNumber || c[i] == "-" || c[i] == ".") }
    func number() -> CGFloat {
      skip()
      var s = ""
      if i < c.count, c[i] == "-" { s.append("-"); i += 1 }
      var dot = false
      while i < c.count, c[i].isNumber || (c[i] == "." && !dot) { if c[i] == "." { dot = true }; s.append(c[i]); i += 1 }
      return CGFloat(Double(s) ?? 0)
    }
    func flag() -> Bool { skip(); let f = c[i] == "1"; i += 1; return f }
  }

  static func path(_ d: String) -> NSBezierPath {
    let p = NSBezierPath()
    let s = Scan(d)
    var cur = NSPoint.zero, start = NSPoint.zero, ctrl: NSPoint?
    var cmd: Character = "M"
    while true {
      if let c = s.command() { cmd = c } else if !s.hasNumber() { break }
      let rel = cmd.isLowercase
      func pt() -> NSPoint { let x = s.number(), y = s.number(); return rel ? NSPoint(x: cur.x + x, y: cur.y + y) : NSPoint(x: x, y: y) }
      switch cmd.lowercased() {
      case "m":
        cur = pt(); start = cur; p.move(to: cur); ctrl = nil
        cmd = rel ? "l" : "L"
      case "l": cur = pt(); p.line(to: cur); ctrl = nil
      case "h": let x = s.number(); cur.x = rel ? cur.x + x : x; p.line(to: cur); ctrl = nil
      case "v": let y = s.number(); cur.y = rel ? cur.y + y : y; p.line(to: cur); ctrl = nil
      case "c":
        let a = pt(), b = pt(), e = pt()
        p.curve(to: e, controlPoint1: a, controlPoint2: b); ctrl = b; cur = e
      case "s":
        let a = ctrl.map { NSPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
        let b = pt(), e = pt()
        p.curve(to: e, controlPoint1: a, controlPoint2: b); ctrl = b; cur = e
      case "a":
        var r = s.number()
        _ = s.number(); _ = s.number()
        let large = s.flag(), sweep = s.flag()
        let e = pt()
        let x1 = (cur.x - e.x) / 2, y1 = (cur.y - e.y) / 2
        let lam = (x1 * x1 + y1 * y1) / (r * r)
        if lam > 1 { r *= lam.squareRoot() }
        let num = r * r * r * r - r * r * y1 * y1 - r * r * x1 * x1, den = r * r * y1 * y1 + r * r * x1 * x1
        let k = (den > 0 ? max(0, num / den).squareRoot() : 0) * (large != sweep ? 1 : -1)
        let cx = k * y1 + (cur.x + e.x) / 2, cy = -k * x1 + (cur.y + e.y) / 2
        let a0 = atan2(cur.y - cy, cur.x - cx) * 180 / .pi, a1 = atan2(e.y - cy, e.x - cx) * 180 / .pi
        p.appendArc(withCenter: NSPoint(x: cx, y: cy), radius: r, startAngle: a0, endAngle: a1, clockwise: !sweep)
        cur = e; ctrl = nil
      case "z": p.close(); cur = start; ctrl = nil
      default: return p
      }
    }
    return p
  }

  static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
  }
  static func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }

  static func stroke(_ p: NSBezierPath, _ c: NSColor, _ w: CGFloat, round: Bool = false) {
    p.lineWidth = w
    p.lineCapStyle = round ? .round : .butt
    p.lineJoinStyle = round ? .round : .miter
    c.setStroke()
    p.stroke()
  }
  static func fill(_ p: NSBezierPath, _ c: NSColor) { c.setFill(); p.fill() }

  static func draw(_ name: String, in r: NSRect, ink: NSColor, pal: Palette) {
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform()
    t.translateX(by: r.minX, yBy: r.maxY)
    t.scaleX(by: r.width / 12, yBy: -r.height / 12)
    t.concat()
    let white = NSColor.white, red = pal.red
    switch name {
    case "heavy":
      fill(rect(1, 3, 10, 6, 1), pal.hazard)
      stroke(path("M3 3l-2 3M6 3l-3 6M9 3l-3 6M11 4l-2 5"), Palette.hex(0x141414), 1.3)
    case "test":
      stroke(path("M4.5 1h3M5 1v4L2 10.5h8L7 5V1"), ink, 1.2, round: true)
      stroke(path("M3.2 8.5h5.6"), ink, 1.2)
    case "build": stroke(path("M2 10l5-5M6 2l4 4-1.5 1.5-4-4z"), ink, 1.3, round: true)
    case "browser":
      stroke(circle(6, 6, 5), ink, 1.1)
      fill(path("M8 4L5 5 4 8l3-1z"), ink)
    case "install": stroke(path("M6 1.5v6M3.5 5L6 7.5 8.5 5M2 9v1.5h8V9"), ink, 1.2, round: true)
    case "bench":
      stroke(path("M1.5 9a4.5 4.5 0 019 0"), ink, 1.2)
      stroke(path("M6 9l2.5-3"), ink, 1.2, round: true)
    case "other": fill(path("M3 2l7 4-7 4z"), ink)
    case "queue": stroke(path("M3 1h6M3 11h6M3.5 1c0 3 5 3 5 5s-5 2-5 5M8.5 1c0 3-5 3-5 5s5 2 5 5"), ink, 1.1)
    case "more":
      stroke(rect(1, 4, 7, 6, 1), ink, 1.1)
      stroke(path("M3 2.5h7v5.5"), ink, 1.1)
    case "quiet": fill(path("M7.5 1.2a4.8 4.8 0 100 9.6a6.5 6.5 0 010-9.6z"), ink)
    case "stuck":
      fill(circle(6, 6, 5.5), red)
      fill(rect(5.3, 2.5, 1.4, 4.5, 0.7), white)
      fill(circle(6, 9, 0.8), white)
    case "battery":
      stroke(rect(0.8, 3.5, 9, 5, 1), ink, 1)
      fill(rect(10.2, 5, 1, 2), ink)
      fill(rect(2, 4.7, 2, 2.6), red)
    case "disk":
      stroke(rect(1, 3, 10, 6, 1.5), ink, 1.1)
      fill(circle(8.5, 6, 0.9), red)
    case "hand":
      fill(circle(6, 6, 5.5), red)
      stroke(path("M4 7V4.5m1.3 2V3.6m1.3 3V3.9m1.3 3.1V5"), white, 1, round: true)
    case "leftover":
      stroke(circle(6, 6, 5), pal.orange, 1.3)
      stroke(path("M6 3v3l2 1.5"), pal.orange, 1.3, round: true)
    default: break
    }
    NSGraphicsContext.restoreGraphicsState()
  }
}

struct BarFrame: Equatable {
  var scroll: CGFloat = 0
  var stripe: CGFloat = 0
}

struct BarLayout {
  static let maxWidth: CGFloat = 132
  static let barW: CGFloat = 3, barGap: CGFloat = 1, barH: CGFloat = 14
  static let barsW: CGFloat = 3 * barW + 2 * barGap
  static let gap: CGFloat = 2
  static let kindIcon: CGFloat = 12
  static let counterIcon: CGFloat = 11
  static let lineH: CGFloat = 1.5
  static let textGap: CGFloat = 1
  static let pitch: CGFloat = 1.5
  static let loopGap: CGFloat = (3 * text("0", .black, glow: false).size().width / pitch).rounded(.up) * pitch
  static let speed: Double = 6.0 * 1.2
  static let minName: CGFloat = 30
  static let font = NSFont.monospacedSystemFont(ofSize: 10, weight: .heavy)
  static let kern: CGFloat = 0.2

  struct Counter { var icon: String; var n: Int?; var red: Bool }

  static func counters(_ s: BarState) -> [Counter] {
    var c: [Counter] = []
    if s.running > 1 { c.append(Counter(icon: "more", n: s.running - 1, red: false)) }
    if s.queued > 0 { c.append(Counter(icon: "queue", n: s.queued, red: false)) }
    if s.stuck > 0 { c.append(Counter(icon: "stuck", n: s.stuck, red: true)) }
    if s.held > 0 { c.append(Counter(icon: "battery", n: s.held, red: false)) }
    if s.needsYou > 0 { c.append(Counter(icon: "hand", n: s.needsYou, red: true)) }
    if s.leftover > 0 { c.append(Counter(icon: "leftover", n: s.leftover, red: false)) }
    if s.diskLow { c.append(Counter(icon: "disk", n: nil, red: false)) }
    return c
  }
  static let dropOrder = ["leftover", "more", "queue", "disk", "battery", "stuck", "hand"]

  static func text(_ t: String, _ c: NSColor, glow: Bool) -> NSAttributedString {
    var a: [NSAttributedString.Key: Any] = [.font: font, .kern: kern, .foregroundColor: c]
    if glow {
      let sh = NSShadow()
      sh.shadowBlurRadius = 3
      sh.shadowOffset = .zero
      sh.shadowColor = c.withAlphaComponent(0.7)
      a[.shadow] = sh
    }
    return NSAttributedString(string: t, attributes: a)
  }
  static func digit(_ n: Int) -> String { n > 9 ? "9" : "\(n)" }
  static var digitW: CGFloat { text("0", .black, glow: false).size().width }
  static func counterW(_ c: Counter) -> CGFloat { c.n == nil ? counterIcon : 18 }

  static func ink(_ t: String) -> NSRect {
    let line = CTLineCreateWithAttributedString(text(t, .black, glow: false))
    return CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
  }

  var width: CGFloat
  var counters: [(Counter, CGFloat)] = []
  var icon: NSRect?
  var name: NSRect?
  var line: NSRect?
  var label = ""
  var textW: CGFloat = 0
  var baseline: CGFloat = 0
  var inkBox = NSRect.zero

  init(_ s: BarState, height h: CGFloat) {
    let y0 = ((h - BarLayout.barH) / 2).rounded(.down)
    var cs = BarLayout.counters(s)
    func countersW() -> CGFloat { cs.reduce(0) { $0 + BarLayout.gap + BarLayout.counterW($1) } }
    guard let job = s.job else {
      var x = BarLayout.barsW
      for c in cs { x += BarLayout.gap; counters.append((c, x)); x += BarLayout.counterW(c) }
      width = x
      return
    }
    width = BarLayout.maxWidth
    let nameX = BarLayout.barsW + BarLayout.gap + BarLayout.kindIcon + BarLayout.gap
    for d in BarLayout.dropOrder where width - countersW() - nameX < BarLayout.minName { cs.removeAll { $0.icon == d } }
    var x = width
    for c in cs.reversed() { x -= BarLayout.counterW(c); counters.insert((c, x), at: 0); x -= BarLayout.gap }
    icon = NSRect(x: BarLayout.barsW + BarLayout.gap, y: y0 + (BarLayout.barH - BarLayout.kindIcon) / 2, width: BarLayout.kindIcon, height: BarLayout.kindIcon)
    let nameW = x - nameX
    line = NSRect(x: nameX, y: y0, width: nameW, height: BarLayout.lineH)
    let floor = y0 + BarLayout.lineH + BarLayout.textGap
    let top = y0 + BarLayout.barH
    name = NSRect(x: nameX, y: floor, width: nameW, height: top - floor)
    label = job.label.uppercased()
    textW = BarLayout.text(label, .black, glow: false).size().width - BarLayout.kern
    let cap = BarLayout.font.capHeight
    var base = floor + (top - floor - cap) / 2
    let g = BarLayout.ink(label)
    if base + g.minY < floor { base = floor - g.minY }
    if base + g.maxY > top { base = max(floor - g.minY, top - g.maxY) }
    baseline = base
    inkBox = NSRect(x: nameX + g.minX, y: base + g.minY, width: g.width, height: g.height)
  }

  var overflow: CGFloat { max(0, textW - (name?.width ?? 0)) }
  var loop: CGFloat { overflow > 0 ? ((textW + BarLayout.loopGap) / BarLayout.pitch).rounded(.up) * BarLayout.pitch : 0 }
}

enum BarDraw {
  static var maskCache: [String: CGImage] = [:]

  static func dotMask(_ size: NSSize, scale: CGFloat) -> CGImage? {
    let key = "\(size.width)x\(size.height)@\(scale)"
    if let m = maskCache[key] { return m }
    let w = Int((size.width * scale).rounded(.up)), h = Int((size.height * scale).rounded(.up))
    guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
    ctx.setFillColor(gray: 0, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.setFillColor(gray: 1, alpha: 1)
    let p = BarLayout.pitch * scale, r = BarLayout.pitch * 0.7 * 0.7071 * scale
    var y = p / 2
    while y < CGFloat(h) + p {
      var x = p / 2
      while x < CGFloat(w) + p { ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)); x += p }
      y += p
    }
    let img = ctx.makeImage()
    if maskCache.count > 16 { maskCache.removeAll() }
    maskCache[key] = img
    return img
  }

  static func led(_ t: String, at p: NSPoint, clip: NSRect, colour: NSColor, glow: Bool) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    let scale = max(2, ctx.userSpaceToDeviceSpaceTransform.a)
    let grid = NSRect(x: clip.minX, y: clip.minY - 2, width: clip.width, height: clip.height + 4)
    guard let mask = dotMask(grid.size, scale: scale) else { return }
    ctx.saveGState()
    ctx.clip(to: NSRect(x: clip.minX, y: clip.minY, width: clip.width, height: clip.height + 2))
    ctx.clip(to: grid, mask: mask)
    BarLayout.text(t, colour, glow: glow).draw(at: p)
    ctx.restoreGState()
  }

  static func image(_ s: BarState, dark: Bool, frame f: BarFrame, height h: CGFloat, moves: BarMoves = []) -> (NSImage, BarLayout) {
    let L = BarLayout(s, height: h)
    let pal = Palette(dark: dark)
    let img = NSImage(size: NSSize(width: L.width, height: h), flipped: false) { _ in
      draw(s, L, pal, f, h, moves)
      return true
    }
    img.isTemplate = false
    return (img, L)
  }

  static func label(_ L: BarLayout, _ pal: Palette, _ c: NSColor, scroll: CGFloat, clip: NSRect) {
    for dx in L.loop > 0 ? [0, L.loop] : [0] {
      led(L.label, at: NSPoint(x: clip.minX - scroll + dx, y: L.baseline + BarLayout.font.descender), clip: clip, colour: c, glow: pal.dark)
    }
  }

  static func hazard(_ line: NSRect, _ pal: Palette, _ c: NSColor, stripe: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: line).addClip()
    Icons.fill(NSBezierPath(rect: line), c)
    var x = line.minX - period * 2 + stripe.truncatingRemainder(dividingBy: period)
    let stripes = NSBezierPath()
    while x < line.maxX + period {
      stripes.move(to: NSPoint(x: x, y: line.minY))
      stripes.line(to: NSPoint(x: x + band, y: line.minY))
      stripes.line(to: NSPoint(x: x + band + line.height, y: line.maxY))
      stripes.line(to: NSPoint(x: x + line.height, y: line.maxY))
      stripes.close()
      x += period
    }
    Icons.fill(stripes, pal.stripeGap)
    NSGraphicsContext.restoreGraphicsState()
  }

  static func draw(_ s: BarState, _ L: BarLayout, _ pal: Palette, _ f: BarFrame, _ h: CGFloat, _ moves: BarMoves = []) {
    let y0 = ((h - BarLayout.barH) / 2).rounded(.down)
    for i in 0..<3 {
      let x = CGFloat(i) * (BarLayout.barW + BarLayout.barGap)
      Icons.fill(Icons.rect(x, y0, BarLayout.barW, BarLayout.barH, 1), pal.track)
      guard let v = s.bars?[i], v > 0 else { continue }
      let c = v > 0.85 ? pal.red : v > 0.6 ? pal.orange : pal.ink
      NSGraphicsContext.saveGraphicsState()
      Icons.rect(x, y0, BarLayout.barW, BarLayout.barH, 1).addClip()
      Icons.fill(Icons.rect(x, y0, BarLayout.barW, max(1, CGFloat(v) * BarLayout.barH)), c)
      NSGraphicsContext.restoreGraphicsState()
    }
    if let job = s.job, let icon = L.icon, let name = L.name, let line = L.line {
      let c = pal.kind(job.kind)
      Icons.draw(job.quiet ? "quiet" : job.heavy ? "heavy" : job.kind, in: icon, ink: c, pal: pal)
      if !moves.contains(.label) { label(L, pal, c, scroll: f.scroll, clip: name) }
      Icons.fill(Icons.rect(line.minX, line.minY, line.width, line.height), pal.lineTrack)
      if job.overdue {
        if !moves.contains(.stripes) { hazard(line, pal, c, stripe: f.stripe) }
      } else if job.usual > 0 {
        let w = (line.width * CGFloat(min(1, job.elapsed / job.usual)) * 2).rounded() / 2
        if w > 0 { Icons.fill(Icons.rect(line.minX, line.minY, w, line.height), c) }
      }
    }
    for (c, x) in L.counters {
      let r = NSRect(x: x, y: y0 + (BarLayout.barH - BarLayout.counterIcon) / 2, width: BarLayout.counterIcon, height: BarLayout.counterIcon)
      Icons.draw(c.icon, in: r, ink: pal.ink, pal: pal)
      guard let n = c.n else { continue }
      let dx = x + BarLayout.counterIcon + 0.5
      let clip = NSRect(x: dx, y: y0, width: BarLayout.digitW, height: BarLayout.barH)
      let base = y0 + (BarLayout.barH - BarLayout.font.capHeight) / 2
      led(BarLayout.digit(n), at: NSPoint(x: dx, y: base + BarLayout.font.descender), clip: clip, colour: c.red ? pal.red : pal.ink, glow: false)
    }
    if s.update { Icons.fill(Icons.circle(L.width - 1.5, h - (h - y0 - BarLayout.barH) / 2, 1.5), pal.ink) }
  }

  static func scroll(_ loop: CGFloat, _ t: Double) -> CGFloat {
    guard loop > 0, t > 0 else { return 0 }
    let off = CGFloat((t * BarLayout.speed).truncatingRemainder(dividingBy: Double(loop)))
    return min(loop - BarLayout.pitch, (off / BarLayout.pitch).rounded(.down) * BarLayout.pitch)
  }

  static func stripe(_ t: Double) -> CGFloat { (CGFloat(t * 7) * 2).rounded(.down) / 2 }
  static let scrollStep = Double(BarLayout.pitch) / BarLayout.speed
  static let stripeStep = 1.0 / 14
  static let period: CGFloat = 2.8, band: CGFloat = 1.4
  static let stripeFrames = 28
}

struct BarMoves: OptionSet {
  let rawValue: Int
  static let label = BarMoves(rawValue: 1)
  static let stripes = BarMoves(rawValue: 2)
}

final class BarMotion: NSView {
  struct Scene: Equatable {
    var label = "", kind = "", dark = false, name = NSRect.zero, line = NSRect.zero, moves: BarMoves = [], since = 0.0, scale: CGFloat = 0, space: NSColorSpace?
  }
  private var scene = Scene()
  private let clip = CALayer(), strip = CALayer(), line = CALayer()
  var rescaled: () -> Void = {}

  override init(frame: NSRect) {
    super.init(frame: frame)
    layer = CALayer()
    wantsLayer = true
    clip.masksToBounds = true
    clip.addSublayer(strip)
    for l in [clip, strip, line] { l.anchorPoint = .zero }
    for l in [clip, line] { layer?.addSublayer(l) }
  }

  required init?(coder: NSCoder) { nil }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func isAccessibilityElement() -> Bool { false }
  override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); rescaled() }

  private func picture(_ r: NSRect, _ draw: () -> Void) -> CGImage? {
    let w = Int((r.width * scene.scale).rounded(.up)), h = Int((r.height * scene.scale).rounded(.up))
    guard let raw = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    let rep = scene.space.flatMap { raw.retagging(with: $0) } ?? raw
    rep.size = NSSize(width: CGFloat(w) / scene.scale, height: CGFloat(h) / scene.scale)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.cgContext.translateBy(x: -r.minX, y: -r.minY)
    draw()
    NSGraphicsContext.current?.flushGraphics()
    return rep.cgImage
  }

  private func run(_ l: CALayer, _ path: String, _ values: [Any], step: Double) {
    let a = CAKeyframeAnimation(keyPath: path)
    a.values = values
    a.keyTimes = (0...values.count).map { NSNumber(value: Double($0) / Double(values.count)) }
    a.calculationMode = .discrete
    a.duration = step * Double(values.count)
    a.repeatCount = .greatestFiniteMagnitude
    a.isRemovedOnCompletion = false
    a.beginTime = l.convertTime(scene.since, from: nil)
    l.add(a, forKey: path)
  }

  var runs: Bool { (!scene.moves.contains(.label) || strip.animation(forKey: "position.x") != nil) && (!scene.moves.contains(.stripes) || line.animation(forKey: "contents") != nil) }

  func show(_ s: BarState, _ L: BarLayout, dark: Bool, _ moves: BarMoves, since: Double, scale: CGFloat, space: NSColorSpace?) {
    let next = moves.isEmpty ? Scene() : Scene(label: L.label, kind: s.job?.kind ?? "", dark: dark, name: L.name ?? .zero, line: L.line ?? .zero, moves: moves, since: since, scale: scale, space: space)
    if next == scene && runs { return }
    scene = next
    let pal = Palette(dark: dark), c = pal.kind(next.kind)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for l in [strip, line] { l.removeAllAnimations(); l.contents = nil; l.contentsScale = max(1, scale) }
    if moves.contains(.label) {
      let r = NSRect(x: next.name.minX, y: next.name.minY, width: L.loop + next.name.width, height: next.name.height + 2)
      clip.frame = NSRect(x: r.minX, y: r.minY, width: next.name.width, height: r.height)
      strip.bounds = NSRect(origin: .zero, size: r.size)
      strip.position = .zero
      strip.contents = picture(r) { BarDraw.label(L, pal, c, scroll: 0, clip: NSRect(origin: next.name.origin, size: NSSize(width: r.width, height: next.name.height))) }
      run(strip, "position.x", (0..<Int((L.loop / BarLayout.pitch).rounded())).map { -CGFloat($0) * BarLayout.pitch }, step: BarDraw.scrollStep)
    }
    if moves.contains(.stripes) {
      line.frame = next.line
      let frames = (0..<BarDraw.stripeFrames).compactMap { k in picture(next.line) { BarDraw.hazard(next.line, pal, c, stripe: CGFloat(k) / 2) } }
      line.contents = frames.first
      if !frames.isEmpty { run(line, "contents", frames, step: BarDraw.stripeStep) }
    }
    CATransaction.commit()
  }
}

func renderPreview(_ args: [String]) -> Int32 {
  guard args.count >= 2, let data = FileManager.default.contents(atPath: args[1]),
        let s = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
    FileHandle.standardError.write("usage: --render-preview <out.png> <state.json> [seconds]\n".data(using: .utf8)!)
    return 2
  }
  let t = args.count > 2 ? Double(args[2]) ?? 0 : 0
  var state = BarState.parse(s)
  state.update = s["updateAvailable"] as? Bool ?? false
  let h: CGFloat = 22
  var report: [String] = []
  for dark in [true, false] {
    let L = BarLayout(state, height: h)
    let still = state.lowPower
    let f = BarFrame(scroll: still ? 0 : BarDraw.scroll(L.loop, t), stripe: still ? 0 : BarDraw.stripe(t))
    let (img, _) = BarDraw.image(state, dark: dark, frame: f, height: h)
    let pw = Int(L.width * 2), ph = Int(h * 2)
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                     isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return 1 }
    rep.size = NSSize(width: L.width, height: h)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    (dark ? NSColor(srgbRed: 30 / 255, green: 30 / 255, blue: 32 / 255, alpha: 1) : NSColor(srgbRed: 236 / 255, green: 236 / 255, blue: 236 / 255, alpha: 1)).setFill()
    NSRect(x: 0, y: 0, width: L.width, height: h).fill()
    img.draw(in: NSRect(x: 0, y: 0, width: L.width, height: h))
    NSGraphicsContext.restoreGraphicsState()
    let base = args[0].hasSuffix(".png") ? String(args[0].dropLast(4)) : args[0]
    let out = "\(base)-\(dark ? "dark" : "light").png"
    guard let png = rep.representation(using: .png, properties: [:]) else { return 1 }
    do { try png.write(to: URL(fileURLWithPath: out)) } catch { return 1 }
    if dark {
      report.append("width \(L.width) px \(pw)x\(ph)")
      if let n = L.name, let l = L.line {
        report.append(String(format: "name x %.1f..%.1f y %.2f..%.2f", n.minX, n.maxX, n.minY, n.maxY))
        report.append(String(format: "ink y %.2f..%.2f line top %.2f gap %.2f top room %.2f", L.inkBox.minY, L.inkBox.maxY, l.maxY, L.inkBox.minY - l.maxY, n.maxY - L.inkBox.maxY))
        report.append(String(format: "text %.1f overflow %.1f loop %.1f scroll %.1f", L.textW, L.overflow, L.loop, f.scroll))
      }
      report.append("counters " + L.counters.map { "\($0.0.icon)@\($0.1)+\(BarLayout.counterW($0.0))" }.joined(separator: " "))
      report.append("max right \(L.counters.map { $0.1 + BarLayout.counterW($0.0) }.max() ?? (L.line?.maxX ?? BarLayout.barsW))")
      report.append("a11y: \(state.words)")
    }
  }
  print(report.joined(separator: "\n"))
  return 0
}

if let i = CommandLine.arguments.firstIndex(of: "--render-preview") {
  exit(renderPreview(Array(CommandLine.arguments[(i + 1)...])))
}

let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

func updateFeed(team: String?) -> URL? {
  guard team == nil, let v = ProcessInfo.processInfo.environment["HEADROOM_UPDATE_FEED"], let u = URL(string: v),
        Update.allowed(u, hosts: [], local: true) else { return nil }
  return u
}

func updateCheck() -> Int32 {
  let team = Update.runningTeam(), feed = updateFeed(team: team)
  let s = Update.session("Headroom/\(appVersion)")
  let work = FileManager.default.temporaryDirectory.appendingPathComponent("headroom-update-check")
  let done = DispatchSemaphore(value: 0)
  var line = "", status: Int32 = 0
  Task.detached {
    do {
      let r = try await Update.latest(s, feed: feed)
      if Update.newer(r.version, than: appVersion) {
        _ = try await Update.prepare(r, s, team: team, work: work, local: feed != nil)
        line = "verified \(r.version)"
      } else {
        line = "current \(appVersion), latest \(r.version)"
      }
    } catch {
      line = "refused: \((error as? Update.Failure)?.reason ?? error.localizedDescription)"
      status = 1
    }
    done.signal()
  }
  done.wait()
  s.invalidateAndCancel()
  try? FileManager.default.removeItem(at: work)
  print(line)
  return status
}

if CommandLine.arguments.contains("--update-check") { exit(updateCheck()) }

final class HeadroomPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}

final class HeadroomBar: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKScriptMessageHandler {
  var item: NSStatusItem!
  var panel: NSPanel!
  var web: WKWebView!
  var server: Process?
  var base: URL?
  var quitting = false
  var loaded = false
  var pinned = false
  var animating = false
  var hoverTimer: Timer?
  var outsideSince: Date?
  var monitors: [Any] = []
  var pollTimer: Timer?
  var pollSeconds: Double = 5
  var wakeSource: DispatchSourceFileSystemObject?
  let updateTeam = Update.runningTeam()
  lazy var updateFeedURL = updateFeed(team: updateTeam)
  var updateLatest: String?
  var updateFailed: String?
  var updating = false
  var updatePending = false
  var jobsRunning = 0
  var updateTimer: Timer?
  let updateWork = FileManager.default.temporaryDirectory.appendingPathComponent("headroom-update")
  var onTop: Bool {
    get { UserDefaults.standard.object(forKey: "onTop") as? Bool ?? true }
    set { UserDefaults.standard.set(newValue, forKey: "onTop"); applyLevel() }
  }

  func applicationDidFinishLaunching(_ note: Notification) {
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let b = item.button {
      b.target = self
      b.action = #selector(clicked(_:))
      b.sendAction(on: [.leftMouseUp, .rightMouseUp])
      b.imagePosition = .imageOnly
    }
    monitors = [
      NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.pointer(); self?.moved() } as Any,
      NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] e in self?.pointer(); self?.moved(); if let self, self.panel?.isVisible == true, let c = self.contentH, c < self.panel.frame.height - 1 { self.fit() }; return e } as Any,
    ]
    motion.rescaled = { [weak self] in DispatchQueue.main.async { self?.redraw() } }
    appearanceWatch = item.button?.observe(\.effectiveAppearance) { [weak self] _, _ in DispatchQueue.main.async { self?.redraw() } }
    for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
      NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
        guard let self, let w = n.object as? NSWindow, w === self.item.button?.window else { return }
        self.redraw()
        if self.panel?.isVisible == true { self.place() }
      }
    }
    redraw()
    openAtLoginOnce()
    makePanel()
    startServer()
    watchWake()
    every(pollSeconds)
    startUpdates()
    if updateTeam == nil, let i = CommandLine.arguments.firstIndex(of: "--panel-test"), CommandLine.arguments.count > i + 2,
       let secs = Double(CommandLine.arguments[i + 1]) { panelTest(secs, CommandLine.arguments[i + 2]) }
  }

  var pointerInside = false, pointerTest = false
  func pointer(_ force: Bool? = nil) {
    if pointerTest && force == nil { return }
    let inside = force ?? (panel?.isVisible == true && panel.frame.contains(NSEvent.mouseLocation))
    guard inside != pointerInside || force != nil else { return }
    pointerInside = inside
    web?.evaluateJavaScript("window.headroomPointer && window.headroomPointer(\(inside))", completionHandler: nil)
  }

  func panelTest(_ secs: Double, _ out: String) {
    pinned = true
    let real = CommandLine.arguments.contains("--real-pointer")
    pointerTest = !real
    open(instant: true)
    var samples: [[String: Any]] = []
    let t0 = Date()
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
      guard let self else { return }
      self.web.evaluateJavaScript("(()=>{const t=document.getElementById('top');scrollTo(0,t.getBoundingClientRect().top+scrollY+40);return scrollY})()", completionHandler: nil)
      Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] t in
        guard let self else { t.invalidate(); return }
        let f = self.panel.frame
        if real { self.pointer() } else { self.pointer(true) }
        let js = "JSON.stringify({y:Math.round(scrollY),h:innerHeight,inside:typeof pointerIn==='undefined'?null:pointerIn,r:[...document.querySelectorAll('main [data-key]')].filter(n=>!n.closest('[data-gone]')).map(n=>[n.dataset.key,Math.round(n.getBoundingClientRect().top)])})"
        let at = Date().timeIntervalSince(t0)
        self.web.evaluateJavaScript(js) { v, _ in if let s = v as? String { samples.append(["t": at, "frameY": f.minY, "frameH": f.height, "page": s]) } }
        if at > secs + 8 {
          t.invalidate()
          if let d = try? JSONSerialization.data(withJSONObject: samples) { try? d.write(to: URL(fileURLWithPath: out)) }
          NSApp.terminate(nil)
        }
      }
    }
  }

  func applicationWillTerminate(_ note: Notification) {
    quitting = true
    server?.terminate()
  }

  func makePanel() {
    panel = HeadroomPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 620),
                    styleMask: [.borderless, .resizable, .nonactivatingPanel],
                    backing: .buffered, defer: true)
    panel.title = "Headroom"
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.minSize = NSSize(width: 260, height: 240)
    panel.animationBehavior = .none
    panel.becomesKeyOnlyIfNeeded = false
    panel.acceptsMouseMovedEvents = true
    panel.delegate = self
    let config = WKWebViewConfiguration()
    config.userContentController.addUserScript(WKUserScript(source: HeadroomBar.iconScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
    config.userContentController.add(self, name: "headroom")
    config.userContentController.addUserScript(WKUserScript(source: "window.headroomShowSystem=\(UserDefaults.standard.bool(forKey: "showSystem"));", injectionTime: .atDocumentStart, forMainFrameOnly: true))
    if let v = UserDefaults.standard.string(forKey: "panelSort"), let d = v.data(using: .utf8), (try? JSONSerialization.jsonObject(with: d)) is [String: Any] {
      config.userContentController.addUserScript(WKUserScript(source: "window.headroomSort=\(v);", injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
    web = WKWebView(frame: panel.contentView!.bounds, configuration: config)
    web.autoresizingMask = [.width, .height]
    web.navigationDelegate = self
    web.setValue(false, forKey: "drawsBackground")
    panel.contentView!.wantsLayer = true
    panel.contentView!.layer?.cornerRadius = 10
    panel.contentView!.layer?.masksToBounds = true
    panel.contentView!.layer?.borderWidth = 1
    panel.contentView!.layer?.borderColor = NSColor.separatorColor.cgColor
    panel.contentView!.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    panel.contentView!.addSubview(web)
    panel.contentView!.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    if let s = UserDefaults.standard.string(forKey: "panelSize") { let z = NSSizeFromString(s); if z.width > 0 { panel.setContentSize(z) } }
    tallest = panel.frame.height
    applyLevel()
  }

  var tallest: CGFloat = 0
  var contentH: CGFloat?
  var fitting = false
  var touring = false

  func setHeight(_ h: CGFloat, over ms: Double? = nil) {
    let f = panel.frame
    guard abs(h - f.height) >= 1 else { return }
    let to = NSRect(x: f.minX, y: f.maxY - h, width: f.width, height: h)
    if fitting && fitTo == to { return }
    fitTo = to
    fitting = true
    if !panel.isVisible || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      panel.setFrame(to, display: true)
      fitting = false
      return
    }
    resizes += 1
    let n = resizes
    NSAnimationContext.runAnimationGroup({ ctx in
      ctx.duration = ms.map { $0 / 1000 } ?? 0.25
      ctx.timingFunction = ms == nil ? CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1) : CAMediaTimingFunction(name: .easeInEaseOut)
      panel.animator().setFrame(to, display: true)
    }, completionHandler: { [weak self] in
      guard let self, n == self.resizes else { return }
      self.fitting = false
    })
  }
  var resizes = 0
  var fitTo: NSRect?

  static let hoverSlack: CGFloat = 6
  var showSystem = UserDefaults.standard.bool(forKey: "showSystem")

  func fit(over ms: Double? = nil) {
    guard let c = contentH, panel != nil, !welcoming, !touring else { return }
    let screenH = (panel.screen ?? NSScreen.main)?.visibleFrame.height ?? tallest
    var h = min(c, tallest, screenH - 4)
    let m = NSEvent.mouseLocation
    if h < panel.frame.height && panel.isVisible && panel.frame.contains(m) { h = max(h, panel.frame.maxY - m.y + HeadroomBar.hoverSlack) }
    setHeight(h, over: ms)
  }

  func windowDidResize(_ note: Notification) {
    if animating || fitting { return }
    tallest = panel.frame.height
    UserDefaults.standard.set(NSStringFromSize(panel.contentView!.frame.size), forKey: "panelSize")
  }

  func windowWillClose(_ note: Notification) { pinned = false }

  func windowDidChangeOcclusionState(_ note: Notification) { redraw() }

  @objc func mouseEntered(with event: NSEvent) {}
  @objc func mouseExited(with event: NSEvent) { hideTip(); fit() }

  func place() {
    guard let b = item.button, let w = b.window, let screen = w.screen ?? NSScreen.main else { panel.center(); return }
    let r = w.convertToScreen(b.convert(b.bounds, to: nil))
    let size = panel.frame.size
    var x = r.minX
    if welcoming { let c = r.minX + BarLayout.barsW / 2; x = min(max(x, c + 12 - size.width), c - 12) }
    x = min(max(x, screen.visibleFrame.minX + 8), screen.visibleFrame.maxX - size.width - 8)
    panel.setFrameOrigin(NSPoint(x: x, y: screen.visibleFrame.maxY - size.height - 2))
    if welcoming { web.evaluateJavaScript("window.headroomWelcomeArrow && window.headroomWelcomeArrow(\(welcomeArrow()))", completionHandler: nil) }
  }

  func welcomeArrow() -> Int {
    guard let b = item.button, let w = b.window else { return 20 }
    return Int((w.convertToScreen(b.convert(b.bounds, to: nil)).minX + BarLayout.barsW / 2 - panel.frame.minX).rounded())
  }

  func applyLevel() {
    guard let p = panel else { return }
    p.isFloatingPanel = onTop
    p.level = onTop ? .floating : .normal
  }

  var fullFrame: NSRect?
  func reveal(_ show: Bool, duration: Double, done: @escaping () -> Void) {
    guard let layer = panel.contentView?.layer else { done(); return }
    let b = layer.bounds
    let mask = CALayer()
    mask.backgroundColor = NSColor.black.cgColor
    mask.anchorPoint = CGPoint(x: 0.5, y: 1)
    mask.position = CGPoint(x: b.midX, y: b.maxY)
    let open = CGRect(x: 0, y: 0, width: b.width, height: b.height), shut = CGRect(x: 0, y: 0, width: b.width, height: 0)
    mask.bounds = show ? open : shut
    layer.mask = mask
    CATransaction.begin()
    CATransaction.setCompletionBlock { [weak self] in
      layer.mask = nil
      done()
    }
    let a = CABasicAnimation(keyPath: "bounds")
    a.fromValue = NSValue(rect: show ? shut : open)
    a.toValue = NSValue(rect: show ? open : shut)
    a.duration = duration
    a.timingFunction = show ? CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0) : CAMediaTimingFunction(controlPoints: 0.7, 0.0, 0.84, 0.0)
    a.fillMode = .forwards
    a.isRemovedOnCompletion = false
    mask.add(a, forKey: "reveal")
    CATransaction.commit()
  }
  func hide(instant: Bool = false, then: (() -> Void)? = nil) {
    touring = false
    guard panel.isVisible, !closing else { then?(); return }
    hideTip()
    web?.evaluateJavaScript("window.headroomOpen && window.headroomOpen(false)", completionHandler: nil)
    pointerInside = false
    if instant || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { panel.orderOut(nil); then?(); return }
    closing = true
    reveal(false, duration: 0.22) { [weak self] in
      guard let self else { return }
      if self.closing { self.panel.orderOut(nil) }
      self.closing = false
      then?()
    }
  }
  var closing = false
  func hideTip() { web?.evaluateJavaScript("window.headroomHideTip && window.headroomHideTip()", completionHandler: nil) }
  func open(instant: Bool = false) {
    if closing { closing = false }
    if !loaded, let u = base { web.load(URLRequest(url: u)); loaded = true }
    let opening = !panel.isVisible
    if opening { fit(); place(); hideTip(); web.evaluateJavaScript("window.headroomOpen && window.headroomOpen(true); window.scrollTo(0,0)", completionHandler: nil) }
    panel.alphaValue = 1
    panel.orderFrontRegardless()
    if opening && !instant && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { reveal(true, duration: 0.34) {} }
    panel.makeKey()
    panel.makeFirstResponder(web)
  }

  var overSince: Date?
  func moved() {
    guard !pinned, let w = item.button?.window, NSEvent.mouseLocation.y >= w.frame.minY - 4, !panel.isVisible else { overSince = nil; return }
    if !mouseOverItem() { overSince = nil; return }
    if overSince != nil { return }
    overSince = Date()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
      guard let self, self.overSince != nil, !self.pinned, self.mouseOverItem() else { self?.overSince = nil; return }
      self.overSince = nil
      self.outsideSince = nil
      self.open()
      self.watchHover()
    }
  }

  func mouseOverItem() -> Bool {
    guard let b = item.button, let w = b.window else { return false }
    return w.convertToScreen(b.convert(b.bounds, to: nil)).insetBy(dx: -2, dy: -4).contains(NSEvent.mouseLocation)
  }

  func watchHover() {
    hoverTimer?.invalidate()
    hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] t in
      guard let self else { t.invalidate(); return }
      if self.pinned || !self.panel.isVisible { t.invalidate(); return }
      let p = NSEvent.mouseLocation
      if self.mouseOverItem() || self.panel.frame.insetBy(dx: -HeadroomBar.hoverSlack, dy: -HeadroomBar.hoverSlack).contains(p) { self.outsideSince = nil; return }
      if self.outsideSince == nil { self.outsideSince = Date(); self.hideTip(); return }
      if Date().timeIntervalSince(self.outsideSince!) > 0.15 { self.hide(); self.outsideSince = nil; t.invalidate() }
    }
  }

  @objc func clicked(_ sender: NSStatusBarButton) {
    if NSApp.currentEvent?.type == .rightMouseUp { showMenu(); return }
    if welcoming { endWelcome(); return }
    if pinned { pinned = false; hide(); return }
    pinned = true
    hoverTimer?.invalidate()
    open()
  }

  @objc func toggleSystem() {
    showSystem.toggle()
    UserDefaults.standard.set(showSystem, forKey: "showSystem")
    web.evaluateJavaScript("window.headroomSystem && window.headroomSystem(\(showSystem))", completionHandler: nil)
  }

  func showMenu() {
    let m = NSMenu()
    if updatesOn {
      var line: NSMenuItem?
      if let reason = updateFailed { line = NSMenuItem(title: "Update failed: \(reason)", action: nil, keyEquivalent: "") }
      else if let v = updateLatest {
        line = NSMenuItem(title: updating ? "Updating to \(v)…" : jobsRunning > 0 ? "Update to \(v) after running jobs" : "Update to \(v)",
                          action: updating ? nil : #selector(installUpdate), keyEquivalent: "")
        line?.target = self
        line?.state = updatePending ? .on : .off
      }
      if let line {
        line.isEnabled = line.action != nil
        m.addItem(line)
        m.addItem(.separator())
      }
    }
    let top = NSMenuItem(title: "Keep on Top", action: #selector(toggleTop), keyEquivalent: "")
    top.state = onTop ? .on : .off
    top.target = self
    m.addItem(top)
    let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
    login.state = SMAppService.mainApp.status == .enabled ? .on : .off
    login.target = self
    m.addItem(login)
    let sys = NSMenuItem(title: "Show System Processes", action: #selector(toggleSystem), keyEquivalent: "")
    sys.state = showSystem ? .on : .off
    sys.target = self
    m.addItem(sys)
    let hold = NSMenuItem(title: "Hold Heavy Work on Battery", action: nil, keyEquivalent: "")
    let sub = NSMenu()
    let current = HeadroomBar.holdPercent()
    for v in [0, 5, 10, 20, 30, 40, 50] {
      let it = NSMenuItem(title: v == 0 ? "Off" : "Below \(v)%", action: #selector(setHold(_:)), keyEquivalent: "")
      it.tag = v
      it.target = self
      it.state = (current ?? 0) == v ? .on : .off
      sub.addItem(it)
    }
    hold.submenu = sub
    m.addItem(hold)
    let margin = NSMenuItem(title: "Memory Margin", action: nil, keyEquivalent: "")
    let msub = NSMenu()
    let mcur = HeadroomBar.marginPercent()
    for v in [0, 10, 15, 25] {
      let it = NSMenuItem(title: "\(v)%", action: #selector(setMargin(_:)), keyEquivalent: "")
      it.tag = v
      it.target = self
      it.state = mcur == v ? .on : .off
      msub.addItem(it)
    }
    margin.submenu = msub
    m.addItem(margin)
    let welcome = NSMenuItem(title: "Welcome", action: #selector(replayWelcome), keyEquivalent: "")
    welcome.target = self
    welcome.isEnabled = base != nil
    m.addItem(welcome)
    let legend = NSMenuItem(title: "Icon Legend", action: #selector(showLegend), keyEquivalent: "")
    legend.target = self
    legend.isEnabled = base != nil
    m.addItem(legend)
    let browser = NSMenuItem(title: "Open in Browser", action: #selector(openBrowser), keyEquivalent: "")
    browser.target = self
    browser.isEnabled = base != nil
    m.addItem(browser)
    if updatesOn {
      let auto = NSMenuItem(title: "Check for Updates Automatically", action: #selector(toggleAutoUpdate), keyEquivalent: "")
      auto.target = self
      auto.state = autoUpdate ? .on : .off
      m.addItem(auto)
      let now = NSMenuItem(title: "Check for Updates", action: #selector(checkUpdate), keyEquivalent: "")
      now.target = self
      m.addItem(now)
    }
    m.addItem(.separator())
    let remove = NSMenuItem(title: "Uninstall Headroom…", action: #selector(uninstall), keyEquivalent: "")
    remove.target = self
    remove.isEnabled = progress == nil
    m.addItem(remove)
    m.addItem(NSMenuItem(title: "Quit Headroom", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    item.menu = m
    item.button?.performClick(nil)
    item.menu = nil
  }

  @objc func toggleTop() { onTop.toggle() }

  var updatesOn: Bool {
    if updateFeedURL != nil { return true }
    let installed = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Headroom.app").resolvingSymlinksInPath().path
    return updateTeam != nil && Bundle.main.bundleURL.resolvingSymlinksInPath().path == installed
  }

  var autoUpdate: Bool {
    get { UserDefaults.standard.object(forKey: "updateAuto") as? Bool ?? true }
    set { UserDefaults.standard.set(newValue, forKey: "updateAuto") }
  }

  func startUpdates() {
    guard updatesOn else { return }
    try? FileManager.default.removeItem(at: updateWork)
    if let v = UserDefaults.standard.string(forKey: "updateLatest"), Update.newer(v, than: appVersion) { setLatest(v) }
    checkIfDue()
    let t = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in self?.checkIfDue() }
    t.tolerance = 600
    RunLoop.main.add(t, forMode: .common)
    updateTimer = t
  }

  func checkIfDue() {
    guard autoUpdate, Update.due(last: UserDefaults.standard.object(forKey: "updateChecked") as? Date, now: Date()) else { return }
    checkUpdate()
  }

  func setLatest(_ v: String?) {
    updateLatest = v
    if let v { UserDefaults.standard.set(v, forKey: "updateLatest") } else { UserDefaults.standard.removeObject(forKey: "updateLatest") }
    show(shown)
    pushUpdate()
  }

  @objc func toggleAutoUpdate() {
    autoUpdate.toggle()
    if autoUpdate { checkUpdate() }
  }

  func pushUpdate() {
    guard pageReady, web != nil else { return }
    var d: [String: Any] = [:]
    if updatesOn {
      if let reason = updateFailed { d = ["state": "failed", "reason": reason]; if let v = updateLatest { d["v"] = v } }
      else if let v = updateLatest { d = ["v": v, "state": updating ? "updating" : updatePending || jobsRunning > 0 ? "after" : "ready"] }
    }
    guard let j = try? JSONSerialization.data(withJSONObject: d), let t = String(data: j, encoding: .utf8) else { return }
    web.evaluateJavaScript("window.headroomUpdate && window.headroomUpdate(\(t))", completionHandler: nil)
  }

  @objc func checkUpdate() {
    guard updatesOn, !updating else { return }
    let s = Update.session("Headroom/\(appVersion)"), feed = updateFeedURL
    Task.detached { [weak self] in
      let r = try? await Update.latest(s, feed: feed)
      s.finishTasksAndInvalidate()
      DispatchQueue.main.async {
        guard let self else { return }
        UserDefaults.standard.set(Date(), forKey: "updateChecked")
        guard let r else { return }
        self.updateFailed = nil
        self.setLatest(Update.newer(r.version, than: appVersion) ? r.version : nil)
      }
    }
  }

  @objc func installUpdate() {
    guard updatesOn, updateLatest != nil, !updating else { return }
    if jobsRunning > 0 { updatePending = true; pushUpdate(); return }
    updatePending = false
    updateFailed = nil
    updating = true
    pushUpdate()
    let s = Update.session("Headroom/\(appVersion)"), feed = updateFeedURL, team = updateTeam, work = updateWork
    Task.detached { [weak self] in
      var result: Result<URL, Update.Failure>
      do {
        let r = try await Update.latest(s, feed: feed)
        guard Update.newer(r.version, than: appVersion) else { throw Update.Failure("no update") }
        result = .success(try await Update.prepare(r, s, team: team, work: work, local: feed != nil))
      } catch {
        result = .failure(error as? Update.Failure ?? Update.Failure("download"))
      }
      s.finishTasksAndInvalidate()
      DispatchQueue.main.async {
        switch result {
        case .success(let src): self?.runInstaller(src)
        case .failure(let f): self?.failUpdate(f.reason)
        }
      }
    }
  }

  func failUpdate(_ reason: String) {
    updating = false
    updateFailed = reason
    try? FileManager.default.removeItem(at: updateWork)
    pushUpdate()
  }

  func runInstaller(_ src: URL) {
    let script = src.appendingPathComponent("Headroom.app/Contents/Resources/install.sh").path
    guard Update.plain(script, dir: false) else { failUpdate("no installer"); return }
    let log = updateWork.appendingPathComponent("install.log")
    FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])
    guard let out = try? FileHandle(forWritingTo: log) else { failUpdate("install"); return }
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = [script, "--from", src.path]
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:\(home)/.local/bin"
    env["HEADROOM_NO_OPEN"] = "1"
    p.environment = env
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = out
    p.standardError = out
    p.terminationHandler = { [weak self] done in
      let ok = done.terminationStatus == 0
      DispatchQueue.main.async { ok ? self?.relaunch() : self?.failUpdate("install") }
    }
    do { try p.run() } catch { failUpdate("install") }
  }
  func relaunch() {
    let app = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Headroom.app").path
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$2\"", "relaunch", String(ProcessInfo.processInfo.processIdentifier), app]
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { failUpdate("relaunch"); return }
    NSApp.terminate(nil)
  }

  static var configURL: URL {
    let env = ProcessInfo.processInfo.environment
    if let c = env["HEADROOM_CONFIG"], !c.isEmpty { return URL(fileURLWithPath: c) }
    let state = env["HEADROOM_STATE"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
      ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Headroom")
    let inState = state.appendingPathComponent("headroom.config.json")
    let beside = URL(fileURLWithPath: "\(headroomDir)/headroom.config.json")
    let fm = FileManager.default
    return !fm.fileExists(atPath: inState.path) && fm.fileExists(atPath: beside.path) ? beside : inState
  }
  static let stopFloor = 20
  static let marginDefault = 0
  static func marginPercent() -> Int {
    guard let d = try? Data(contentsOf: configURL), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
          let q = j["queue"] as? [String: Any], let v = q["reserveFreePercent"] as? Int else { return marginDefault }
    return v
  }
  @objc func setMargin(_ sender: NSMenuItem) {
    let url = HeadroomBar.configURL
    var j: [String: Any] = [:]
    if let d = try? Data(contentsOf: url) {
      guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { NSSound.beep(); return }
      j = o
    }
    var q = j["queue"] as? [String: Any] ?? [:]
    if sender.tag == HeadroomBar.marginDefault { q.removeValue(forKey: "reserveFreePercent") } else { q["reserveFreePercent"] = sender.tag }
    if q.isEmpty { j.removeValue(forKey: "queue") } else { j["queue"] = q }
    guard let out = try? JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .sortedKeys]) else { return }
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let tmp = url.appendingPathExtension("tmp")
    do { try out.write(to: tmp); _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp) } catch {
      do { try FileManager.default.moveItem(at: tmp, to: url) } catch { NSSound.beep() }
    }
  }
  static func holdPercent() -> Int? {
    guard let d = try? Data(contentsOf: configURL), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
          let h = j["hold"] as? [String: Any], let v = h["batteryPercent"] as? Int else { return nil }
    return v
  }
  @objc func setHold(_ sender: NSMenuItem) {
    let url = HeadroomBar.configURL
    var j: [String: Any] = [:]
    if let d = try? Data(contentsOf: url) {
      guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { NSSound.beep(); return }
      j = o
    }
    var h = j["hold"] as? [String: Any] ?? [:]
    h["batteryPercent"] = sender.tag == 0 ? NSNull() : sender.tag
    j["hold"] = h
    var st = j["stop"] as? [String: Any] ?? [:]
    if sender.tag > 0 && sender.tag < HeadroomBar.stopFloor { st["batteryPercent"] = sender.tag } else { st.removeValue(forKey: "batteryPercent") }
    if st.isEmpty { j.removeValue(forKey: "stop") } else { j["stop"] = st }
    guard let out = try? JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .sortedKeys]) else { return }
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let tmp = url.appendingPathExtension("tmp")
    do { try out.write(to: tmp); _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp) } catch {
      do { try FileManager.default.moveItem(at: tmp, to: url) } catch { NSSound.beep() }
    }
  }
  @objc func toggleLogin() {
    do {
      if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
    } catch { NSSound.beep() }
  }
  func openAtLoginOnce() {
    let key = "openAtLoginSet"
    guard !UserDefaults.standard.bool(forKey: key) else { return }
    if SMAppService.mainApp.status != .enabled { guard (try? SMAppService.mainApp.register()) != nil else { return } }
    UserDefaults.standard.set(true, forKey: key)
  }
  var pageReady = false
  var stateSeen = false
  static let legendVersion = 3
  var welcomePending = UserDefaults.standard.integer(forKey: "legendSeen") < HeadroomBar.legendVersion
  var tourPending = false
  var welcoming = false
  var welcomeStill = false
  var welcomeTimer: Timer?

  func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { pageReady = false }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    pageReady = true
    pushUpdate()
    if welcomePending { if stateSeen { playWelcome() } } else if tourPending { playTour() }
  }

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    guard let body = message.body as? String else { return }
    if body == "welcomeDone" { endWelcome() }
    if body == "update" { installUpdate() }
    let hm = body.hasPrefix("height:") ? body.dropFirst(7).split(separator: ":").compactMap { Double($0) } : []
    if let h = hm.first, h > 0 {
      contentH = CGFloat(h)
      if panel.isVisible { fit(over: hm.count > 1 && hm[1] > 0 ? hm[1] : nil); if !fitting { place() } }
    }
    if body.hasPrefix("sort:"), let d = body.dropFirst(5).data(using: .utf8), (try? JSONSerialization.jsonObject(with: d)) is [String: Any] {
      UserDefaults.standard.set(String(body.dropFirst(5)), forKey: "panelSort")
    }
  }

  func playWelcome() {
    welcomePending = false
    UserDefaults.standard.set(HeadroomBar.legendVersion, forKey: "legendSeen")
    UserDefaults.standard.removeObject(forKey: "tourShown")
    welcomeTimer?.invalidate()
    welcoming = true
    pinned = true
    hoverTimer?.invalidate()
    overSince = nil
    closing = false
    if panel.isVisible { hideTip(); panel.orderOut(nil) }
    setHeight(tallest)
    place()
    let arrowX = welcomeArrow()
    let still = shown.lowPower || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let js = "typeof window.headroomWelcome === 'function' ? window.headroomWelcome({ still: \(still), arrowX: \(arrowX) }) : ''"
    web.evaluateJavaScript(js) { [weak self] result, _ in
      guard let self, self.welcoming else { return }
      let mode = result as? String ?? ""
      if mode.isEmpty { self.welcoming = false; self.pinned = false; return }
      self.welcomeStill = mode == "still"
      self.open(instant: self.welcomeStill)
      self.welcomeTimer = Timer.scheduledTimer(withTimeInterval: self.welcomeStill ? 10 : 24, repeats: false) { [weak self] _ in self?.endWelcome() }
    }
  }

  func endWelcome() {
    let clean: () -> Void = { [weak self] in self?.web.evaluateJavaScript("window.headroomWelcomeEnd && window.headroomWelcomeEnd()", completionHandler: nil) }
    guard welcoming else { clean(); return }
    welcoming = false
    welcomeTimer?.invalidate()
    welcomeTimer = nil
    pinned = false
    outsideSince = nil
    hide(instant: welcomeStill, then: clean)
  }

  @objc func replayWelcome() {
    if pageReady { playWelcome() } else { welcomePending = true }
  }

  func playTour() {
    tourPending = false
    pinned = true
    hoverTimer?.invalidate()
    touring = true
    setHeight(tallest)
    open()
    web.evaluateJavaScript("window.headroomTour && window.headroomTour()", completionHandler: nil)
  }

  @objc func showLegend() {
    if welcoming {
      welcoming = false
      welcomeTimer?.invalidate()
      welcomeTimer = nil
      web.evaluateJavaScript("window.headroomWelcomeEnd && window.headroomWelcomeEnd()", completionHandler: nil)
    }
    pinned = true
    hoverTimer?.invalidate()
    open()
    if pageReady { playTour() } else { tourPending = true }
  }

  @objc func openBrowser() { if let u = base { NSWorkspace.shared.open(u) } }

  var progress: NSPanel?

  @objc func uninstall() {
    let a = NSAlert()
    a.messageText = "Uninstall Headroom?"
    a.informativeText = "Hooks, plugin, app and the headroom command."
    let box = NSButton(checkboxWithTitle: "Also delete history", target: nil, action: nil)
    a.accessoryView = box
    a.addButton(withTitle: "Uninstall")
    a.addButton(withTitle: "Cancel")
    NSApp.activate(ignoringOtherApps: true)
    guard a.runModal() == .alertFirstButtonReturn else { return }
    runUninstall(purge: box.state == .on)
  }

  func showProgress() -> NSTextField {
    let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 64), styleMask: [.titled], backing: .buffered, defer: false)
    p.title = "Uninstalling Headroom"
    p.isReleasedWhenClosed = false
    p.level = .floating
    let spin = NSProgressIndicator(frame: NSRect(x: 16, y: 22, width: 20, height: 20))
    spin.style = .spinning
    spin.controlSize = .small
    spin.startAnimation(nil)
    let label = NSTextField(labelWithString: "…")
    label.frame = NSRect(x: 44, y: 22, width: 300, height: 20)
    label.lineBreakMode = .byTruncatingMiddle
    label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    p.contentView?.addSubview(spin)
    p.contentView?.addSubview(label)
    p.center()
    p.orderFrontRegardless()
    progress = p
    return label
  }

  func runUninstall(purge: Bool) {
    let fm = FileManager.default
    let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/headroom").path
    guard let bin = fm.isExecutableFile(atPath: bundled) ? bundled : findBinary() else { NSSound.beep(); return }
    quitting = true
    server?.terminate()
    pinned = false
    panel.orderOut(nil)
    web.loadHTMLString("", baseURL: nil)
    loaded = false
    let label = showProgress()
    let home = fm.homeDirectoryForCurrentUser.path
    let p = Process()
    p.executableURL = URL(fileURLWithPath: bin)
    p.arguments = ["uninstall", "--all", "--yes"] + (purge ? ["--purge"] : [])
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin") + ":\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin"
    p.environment = env
    p.standardInput = FileHandle.nullDevice
    let out = Pipe()
    p.standardOutput = out
    p.standardError = out
    var lines: [String] = []
    out.fileHandleForReading.readabilityHandler = { h in
      let d = h.availableData
      guard !d.isEmpty, let text = String(data: d, encoding: .utf8) else { return }
      DispatchQueue.main.async {
        lines += text.split(separator: "\n").map(String.init)
        if let last = lines.last { label.stringValue = last }
      }
    }
    p.terminationHandler = { [weak self] done in
      let status = done.terminationStatus
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
        out.fileHandleForReading.readabilityHandler = nil
        let rest = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        lines += rest.split(separator: "\n").map(String.init)
        self?.finishUninstall(status, lines)
      }
    }
    do { try p.run() } catch {
      finishUninstall(-1, ["failed: \(bin): \(error.localizedDescription)"])
    }
  }

  func finishUninstall(_ status: Int32, _ lines: [String]) {
    progress?.close()
    progress = nil
    if status != 0 {
      let a = NSAlert()
      a.messageText = "Uninstall stopped"
      a.informativeText = (lines.filter { $0.hasPrefix("failed") }.suffix(5) + (lines.contains { $0.hasPrefix("failed") } ? [] : lines.suffix(3))).joined(separator: "\n")
      NSApp.activate(ignoringOtherApps: true)
      a.runModal()
      quitting = false
      startServer()
      return
    }
    try? SMAppService.mainApp.unregister()
    let id = Bundle.main.bundleIdentifier ?? "com.buildbias.headroom"
    UserDefaults.standard.removePersistentDomain(forName: id)
    let fm = FileManager.default
    let library = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library")
    for sub in ["Preferences", "Caches", "HTTPStorages", "WebKit", "Saved Application State"] {
      let dir = library.appendingPathComponent(sub)
      for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where name == id || name.hasPrefix(id + ".") {
        try? fm.removeItem(at: dir.appendingPathComponent(name))
      }
    }
    if let brew = lines.first(where: { $0.contains("brew uninstall --cask headroom") }) {
      let a = NSAlert()
      a.messageText = "Homebrew"
      a.informativeText = brew
      NSApp.activate(ignoringOtherApps: true)
      a.runModal()
    } else {
      try? fm.trashItem(at: Bundle.main.bundleURL, resultingItemURL: nil)
    }
    exit(0)
  }

  func startServer() {
    headroomDir = findHeadroomDir()
    let p = Process()
    if let bin = findBinary() { p.executableURL = URL(fileURLWithPath: bin); p.arguments = ["view", "--port", "0"] }
    else if let node = findNode() { p.executableURL = URL(fileURLWithPath: node); p.arguments = ["\(headroomDir)/headroom.mjs", "view", "--port", "0"] }
    else { p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = ["node", "\(headroomDir)/headroom.mjs", "view", "--port", "0"] }
    p.currentDirectoryURL = URL(fileURLWithPath: headroomDir)
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    out.fileHandleForReading.readabilityHandler = { [weak self] h in
      let data = h.availableData
      guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
      for line in text.split(separator: "\n") where line.hasPrefix("http") {
        DispatchQueue.main.async {
          guard let self, let u = URL(string: String(line)) else { return }
          self.base = u
          self.web.load(URLRequest(url: u))
          self.loaded = true
          self.poll()
        }
      }
    }
    p.terminationHandler = { [weak self] _ in
      DispatchQueue.main.async {
        guard let self, !self.quitting else { return }
        self.base = nil
        self.show(BarState())
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.startServer() }
      }
    }
    do { try p.run(); server = p } catch {
      DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.startServer() }
    }
  }

  func every(_ s: Double) {
    pollSeconds = s
    pollTimer?.invalidate()
    let t = Timer(timeInterval: s, repeats: true) { [weak self] _ in self?.poll() }
    t.tolerance = s / 10
    RunLoop.main.add(t, forMode: .common)
    pollTimer = t
  }

  func watchWake() {
    wakeSource?.cancel()
    wakeSource = nil
    let env = ProcessInfo.processInfo.environment
    let dir = env["HEADROOM_STATE"].flatMap { $0.isEmpty ? nil : $0 } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Headroom").path
    let file = "\(dir)/wake"
    let made = Darwin.open(file, O_WRONLY | O_CREAT, 0o644)
    if made >= 0 { Darwin.close(made) }
    let fd = Darwin.open(file, O_EVTONLY)
    guard fd >= 0 else { DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.watchWake() }; return }
    let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .attrib, .extend, .delete, .rename], queue: .main)
    s.setEventHandler { [weak self, unowned s] in
      guard let self else { return }
      if !s.data.isDisjoint(with: [.delete, .rename]) { self.watchWake() }
      self.poll()
    }
    s.setCancelHandler { Darwin.close(fd) }
    s.resume()
    wakeSource = s
  }

  func poll() {
    guard let b = base, let u = URL(string: "api/state", relativeTo: b) else { return }
    var req = URLRequest(url: u)
    req.cachePolicy = .reloadIgnoringLocalCacheData
    req.timeoutInterval = 10
    URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
      guard let data, let s = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
      let parsed = BarState.parse(s)
      let jobs = ((s["headroom"] as? [String: Any])?["running"] as? [Any])?.count ?? 0
      let working = ((s["agents"] as? [[String: Any]]) ?? []).contains { a in
        a["ended"] as? Bool != true && a["idle"] as? Bool == false && (a["waiting"] == nil || a["waiting"] is NSNull)
      }
      let seconds = BarState.num(((s["limits"] as? [String: Any])?["queue"] as? [String: Any])?["pollSeconds"])
      DispatchQueue.main.async {
        guard let self else { return }
        if let seconds, seconds > 0, seconds != self.pollSeconds { self.every(seconds) }
        let was = self.jobsRunning
        self.jobsRunning = jobs
        self.keepAwake(jobs > 0 || working)
        if self.updatePending && jobs == 0 { self.installUpdate() } else if (was > 0) != (jobs > 0) { self.pushUpdate() }
        self.show(parsed)
        if !self.stateSeen { self.stateSeen = true; if self.pageReady && self.welcomePending { self.playWelcome() } }
      }
    }.resume()
  }

  var awakeID: IOPMAssertionID = 0
  var awake = false
  func keepAwake(_ on: Bool) {
    guard on != awake else { return }
    if on {
      awake = IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                          "Headroom: jobs or agents at work" as CFString, &awakeID) == kIOReturnSuccess
    } else {
      IOPMAssertionRelease(awakeID)
      awake = false
    }
  }

  static let iconNames = ["terminal", "testtube.2", "hammer", "gauge.with.needle", "safari", "tray.and.arrow.down", "shippingbox",
                          "hourglass", "arrow.triangle.2.circlepath", "hand.raised.fill", "memorychip", "clock.arrow.circlepath", "clock", "square.stack.3d.up", "arrow.up.arrow.down", "battery.50percent", "internaldrive", "arrow.down.circle"]

  static func iconScript() -> String {
    var parts: [String] = []
    for name in iconNames {
      let cfg = NSImage.SymbolConfiguration(pointSize: 28, weight: .regular).applying(NSImage.SymbolConfiguration(paletteColors: [.black]))
      guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg),
            let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
            let png = rep.representation(using: .png, properties: [:]) else { continue }
      parts.append("\"\(name)\":\"data:image/png;base64,\(png.base64EncodedString())\"")
    }
    return "window.headroomIcons={" + parts.joined(separator: ",") + "};"
  }

  var shown = BarState()
  var drawn: (BarState, Bool, BarMoves, CGFloat)?
  var layout: BarLayout?
  var laidOut: (BarState, CGFloat)?
  var animStart = CACurrentMediaTime()
  let motion = BarMotion(frame: .zero)
  var appearanceWatch: NSKeyValueObservation?

  var isDark: Bool { item.button?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }

  func show(_ s: BarState) {
    var v = s
    v.bars = s.bars?.map { ($0 * 28).rounded() / 28 }
    if let j = s.job { v.job!.elapsed = j.usual > 0 ? (min(1, j.elapsed / j.usual) * 200).rounded() / 200 * j.usual : 0 }
    v.update = updateLatest != nil
    if v.job?.label != shown.job?.label { animStart = CACurrentMediaTime() }
    shown = v
    redraw()
  }

  var moves: BarMoves {
    guard shown.job != nil, !shown.lowPower else { return [] }
    var out: BarMoves = []
    if layout?.overflow ?? 0 > 0 { out.insert(.label) }
    if shown.job?.overdue == true && panel?.isVisible == true { out.insert(.stripes) }
    return out
  }

  func redraw() {
    guard let b = item.button else { return }
    let h = NSStatusBar.system.thickness
    if laidOut?.0 != shown || laidOut?.1 != h { layout = BarLayout(shown, height: h); laidOut = (shown, h) }
    guard let L = layout else { return }
    let dark = isDark, moves = moves
    if drawn == nil || drawn!.0 != shown || drawn!.1 != dark || drawn!.2 != moves || drawn!.3 != h {
      drawn = (shown, dark, moves, h)
      b.image = BarDraw.image(shown, dark: dark, frame: BarFrame(), height: h, moves: moves).0
      b.imagePosition = .imageOnly
      b.title = ""
      item.length = L.width
      b.setAccessibilityLabel(shown.words)
      b.toolTip = nil
    }
    if motion.superview !== b { b.addSubview(motion) }
    let at = b.cell?.imageRect(forBounds: b.bounds) ?? b.bounds
    motion.frame = NSRect(x: at.minX, y: at.minY, width: L.width, height: h)
    motion.show(shown, L, dark: dark, moves, since: animStart, scale: b.window?.backingScaleFactor ?? 2, space: b.window?.colorSpace)
  }
}

let app = NSApplication.shared
let delegate = HeadroomBar()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
