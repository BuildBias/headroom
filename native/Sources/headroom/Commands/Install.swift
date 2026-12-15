import Foundation
import HeadroomCore

enum InstallCommand {
  static var HOOKS: String { Hook.HOOKS }
  static let AGENTS = ["claude", "codex"]
  static let FLAGS: Set<String> = ["--claude", "--codex", "--dry-run"]
  static let kin = re("(?:^|[/\\s\"'])(?:headroom|gate)(?:\\.mjs)?(?=[/\\s\"']|$)", "i")

  static func file(_ agent: String, _ home: String) -> String {
    agent == "claude" ? joinPath(home, ".claude", "settings.json") : joinPath(home, ".codex", "hooks.json")
  }

  static func commands(_ current: JSON) -> [(event: String, command: String)] {
    current["hooks"].entries.flatMap { event, groups in
      groups.array.flatMap { g in g["hooks"].array.compactMap { $0["command"].asString.map { (event, $0) } } }
    }
  }

  static func foreign(_ current: JSON, _ dir: String = HOOKS) -> [(event: String, command: String)] {
    commands(current).filter { kin.test($0.command) && !$0.command.contains("\"\(dir)/") }
  }

  static func pluginOn(_ current: JSON) -> String? {
    current["enabledPlugins"].entries.first { $0.0.hasPrefix("headroom@") && $0.1 == .bool(true) }?.0
  }

  static func diff(_ path: String, _ old: String?, _ new: String) -> String {
    let dir = NSTemporaryDirectory() + "headroom-diff-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: dir) }
    guard (try? mkdirp(dir)) != nil, (try? writeText(dir + "/a", old ?? "")) != nil, (try? writeText(dir + "/b", new)) != nil else { return "" }
    let r = Native.run("/usr/bin/diff", ["-u", "-L", old == nil ? "/dev/null" : path, "-L", path, dir + "/a", dir + "/b"], timeout: 10)
    return r.out.hasSuffix("\n") ? String(r.out.dropLast()) : r.out
  }

  static func write(_ path: String, _ text: String) throws {
    let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    try mkdirp((real as NSString).deletingLastPathComponent)
    let tmp = "\(real).headroom-\(getpid())"
    try writeText(tmp, text)
    if let mode = (try? FileManager.default.attributesOfItem(atPath: real))?[.posixPermissions] {
      try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: tmp)
    }
    guard rename(tmp, real) == 0 else {
      try? FileManager.default.removeItem(atPath: tmp)
      throw JSONError(message: "cannot replace \(real)")
    }
  }

  static func printOnly(_ c: CLI) throws {
    let flags = c.flags
    let agent = AGENTS.first { flags.contains($0) }
    let at = flags.firstIndex(of: "--into")
    let file = at.flatMap { $0 + 1 < flags.count ? flags[$0 + 1] : nil }
    if at != nil && (agent == nil || file == nil || file!.isEmpty) {
      return c.fail("install --print --into needs an agent and a file: install --print codex --into ~/.codex/hooks.json")
    }
    guard let agent else { return c.out(Hook.installText()) }
    guard let file else { return c.out(Hook.hookConfig(HOOKS, agent).stringify(2)) }
    var current: JSON = .emptyObject
    if fileExists(file) {
      do {
        guard let text = readText(file) else { throw JSONError(message: "EISDIR: illegal operation on a directory, read") }
        current = try JSON.parse(text.isEmpty ? "{}" : text)
      } catch {
        return c.fail("\(file) is not valid JSON: \(error)")
      }
    }
    if !current.truthy { return }
    c.out(Hook.mergeHooks(current, flags.contains("--remove") ? ["hooks": .emptyObject] : Hook.hookConfig(HOOKS, agent), HOOKS).stringify(2))
  }

  static func run(_ c: CLI) throws {
    if c.flags.contains("--print") { return try printOnly(c) }
    apply(c, remove: false)
  }

  static func uninstall(_ c: CLI) throws {
    if c.flags.contains("--all") { return try UninstallCommand.run(c) }
    apply(c, remove: true)
  }

  static func record(_ env: [String: String] = Env.current) -> String { joinPath(Paths.stateDir(env), "installed.json") }

  static func created(_ env: [String: String] = Env.current) -> [String] {
    guard let text = readText(record(env)), let j = try? JSON.parse(text) else { return [] }
    return j["created"].array.compactMap(\.asString)
  }

  static func setCreated(_ path: String, _ on: Bool) {
    var list = created().filter { $0 != path }
    if on { list.append(path) }
    if list.isEmpty {
      try? FileManager.default.removeItem(atPath: record())
      return
    }
    try? write(record(), JSON([("created", JSON(list))]).stringify(2) + "\n")
  }

  static func backups(_ path: String) -> [String] {
    let dir = (path as NSString).deletingLastPathComponent, name = (path as NSString).lastPathComponent
    return ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [])
      .filter { $0 == name + ".bak-headroom" || $0.hasPrefix(name + ".bak-headroom-") }
      .map { joinPath(dir, $0) }
  }

  static func modified(_ p: String) -> Date { ((try? FileManager.default.attributesOfItem(atPath: p))?[.modificationDate] as? Date) ?? .distantPast }

  @discardableResult
  static func backup(_ path: String) throws -> String {
    let b = path + ".bak-headroom", tmp = "\(b).\(getpid())"
    try? FileManager.default.removeItem(atPath: tmp)
    try FileManager.default.copyItem(atPath: URL(fileURLWithPath: path).resolvingSymlinksInPath().path, toPath: tmp)
    guard rename(tmp, b) == 0 else {
      try? FileManager.default.removeItem(atPath: tmp)
      throw JSONError(message: "cannot write \(b)")
    }
    for old in backups(path) where old != b { try? FileManager.default.removeItem(atPath: old) }
    return b
  }

  @discardableResult
  static func collapse(_ path: String, dry: Bool) -> Int {
    let all = backups(path).sorted { modified($0) > modified($1) }
    let b = path + ".bak-headroom"
    guard let newest = all.first, all.count > 1 || newest != b else { return 0 }
    if dry { return all.count - 1 }
    for old in all.dropFirst() { try? FileManager.default.removeItem(atPath: old) }
    if newest != b { _ = rename(newest, b) }
    return all.count - 1
  }

  static func dropsFile(_ agent: String, _ path: String, stripped: JSON, next: JSON) -> Bool {
    guard agent == "codex", next.isObject, next.keys.isEmpty else { return false }
    return created().contains(path) || stripped == ["hooks": .emptyObject]
  }

  static func dropFile(_ path: String) throws {
    try FileManager.default.removeItem(atPath: path)
    for b in backups(path) { try? FileManager.default.removeItem(atPath: b) }
    setCreated(path, false)
  }

  static func leftAlone(_ c: CLI, _ others: [(event: String, command: String)]) {
    if !others.isEmpty { c.out(others.map { "  left alone: \($0.event): \($0.command)" }.joined(separator: "\n")) }
  }

  static func apply(_ c: CLI, remove: Bool) {
    let name = remove ? "uninstall" : "install"
    if let bad = c.flags.first(where: { !FLAGS.contains($0) }) { return c.fail("\(name): unknown option \(bad); use --claude, --codex, --dry-run") }
    let home = Paths.home()
    let dry = c.flags.contains("--dry-run")
    let asked = AGENTS.filter { c.flags.contains("--\($0)") }
    let found = AGENTS.filter { a in
      var isDir: ObjCBool = false
      return FileManager.default.fileExists(atPath: joinPath(home, a == "claude" ? ".claude" : ".codex"), isDirectory: &isDir) && isDir.boolValue
    }
    let agents = asked.isEmpty ? found : asked
    if agents.isEmpty { return c.fail("\(name): no Claude Code (~/.claude) or Codex (~/.codex) found; pass --claude or --codex") }
    for agent in agents {
      let path = file(agent, home)
      let old = fileExists(path) ? readText(path) : nil
      var current: JSON = .emptyObject
      if let old, !old.jsTrim.isEmpty {
        do { current = try JSON.parse(old) } catch {
          c.fail("\(agent): \(path) is not valid JSON, left unchanged: \(error)")
          continue
        }
        if !current.isObject {
          c.fail("\(agent): \(path) is not a JSON object, left unchanged")
          continue
        }
      }
      let others = foreign(current)
      if !remove {
        if agent == "claude", let plugin = pluginOn(current) {
          c.out("\(agent): plugin \(plugin) is on; its hooks run, \(path) unchanged")
          continue
        }
        if !others.isEmpty {
          c.fail("\(agent): \(path) already has Headroom or Gate hooks from elsewhere; not adding a second copy:\n" + others.map { "  \($0.event): \($0.command)" }.joined(separator: "\n"))
          continue
        }
      }
      var next = Hook.mergeHooks(current, remove ? ["hooks": .emptyObject] : Hook.hookConfig(HOOKS, agent), HOOKS)
      let stripped = next
      if remove && next["hooks"].isObject && next["hooks"].keys.isEmpty { next.remove("hooks") }
      if remove && old != nil && dropsFile(agent, path, stripped: stripped, next: next) {
        leftAlone(c, others)
        if dry {
          c.out("\(agent): dry run, would remove \(path)")
          continue
        }
        do {
          try dropFile(path)
          c.out("\(agent): removed \(path)")
        } catch {
          c.fail("\(agent): could not remove \(path): \(error)")
        }
        continue
      }
      if next == current {
        if !dry { collapse(path, dry: false) }
        c.out("\(agent): \(path) \(remove ? "has no Headroom hooks" : "already has Headroom's hooks"), unchanged")
        if remove { leftAlone(c, others) }
        continue
      }
      let text = next.stringify(2) + "\n"
      c.out(diff(path, old, text))
      if remove { leftAlone(c, others) }
      if dry {
        c.out("\(agent): dry run, \(path) unchanged")
        continue
      }
      do {
        let saved: String? = old != nil ? try backup(path) : nil
        try write(path, text)
        if !remove && old == nil && agent == "codex" { setCreated(path, true) }
        c.out("\(agent): wrote \(path)\(saved.map { ", backup \($0)" } ?? "")")
      } catch {
        c.fail("\(agent): could not write \(path): \(error)")
      }
    }
    if !remove && agents.contains("codex"), let toml = readText(joinPath(home, ".codex", "config.toml")),
       re("^\\s*(?:codex_)?hooks\\s*=\\s*false", "m").test(toml) {
      c.out("codex: hooks are off in ~/.codex/config.toml")
    }
  }
}
