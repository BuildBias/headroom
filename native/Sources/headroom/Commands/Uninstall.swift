import Foundation
import HeadroomCore

final class UninstallCommand {
  static let APP_ID = "com.buildbias.headroom"
  static let FLAGS: Set<String> = ["--all", "--purge", "--yes", "--dry-run", "--force"]
  static let LEFTOVERS = ["Preferences", "Caches", "HTTPStorages", "WebKit", "Saved Application State"]
  static let script = re("\"([^\"]*)/hooks/(?:pretool|session-start|event|tell)\\.sh\"")

  let c: CLI
  let home: String
  let dry: Bool
  let purge: Bool
  let force: Bool
  let login: Bool

  init(_ c: CLI) {
    self.c = c
    home = Paths.home()
    dry = c.flags.contains("--dry-run")
    purge = c.flags.contains("--purge")
    force = c.flags.contains("--force")
    login = Self.real(home) == Self.real(Self.loginHome())
  }

  static func run(_ c: CLI) throws {
    if let bad = c.flags.first(where: { !FLAGS.contains($0) }) {
      return c.fail("uninstall --all: unknown option \(bad); use --purge, --yes, --dry-run, --force")
    }
    let u = UninstallCommand(c)
    if !c.flags.contains("--yes") && !u.dry {
      guard isatty(0) != 0 else { return c.fail("uninstall --all: pass --yes to confirm") }
      print("Uninstall Headroom: hooks, plugin, app, command\(u.purge ? ", history" : "")? [y/N] ", terminator: "")
      fflush(stdout)
      let a = (readLine() ?? "").jsTrim.lowercased()
      guard a == "y" || a == "yes" else { return u.line("nothing removed") }
    }
    u.jobs()
    u.plugin()
    u.hooks()
    u.apps()
    u.leftovers()
    u.cli()
    u.data()
    u.line(u.dry ? "dry run: nothing changed" : "done")
  }

  static func loginHome() -> String {
    guard let pw = getpwuid(getuid()), let d = pw.pointee.pw_dir else { return NSHomeDirectory() }
    return String(cString: d)
  }

  static func real(_ p: String) -> String { URL(fileURLWithPath: p).resolvingSymlinksInPath().standardizedFileURL.path }

  func line(_ s: String) {
    c.out(s)
    fflush(stdout)
  }

  func removed(_ what: String) { line(dry ? "would remove \(what)" : "removed \(what)") }

  func kept(_ what: String) { line("kept \(what)") }

  func failed(_ what: String) {
    line("failed: \(what)")
    c.exitCode = 1
  }

  func remove(_ path: String) -> Bool {
    if dry { return true }
    do {
      try FileManager.default.removeItem(atPath: path)
      return true
    } catch {
      failed("\(path): \(error.localizedDescription)")
      return false
    }
  }

  func list(_ dir: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).sorted() }

  func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }

  func jobs() {
    let path = joinPath(Paths.stateDir(), "headroom.db")
    guard fileExists(path), let db = try? Database(path: path) else { return line("jobs: none running") }
    defer { db.close() }
    try? db.exec("PRAGMA busy_timeout = 5000")
    func live() -> [JSON] {
      ((try? db.prepare("SELECT * FROM jobs ORDER BY id").all()) ?? []).filter { Store.alive($0["pid"]) || Store.alive($0["child_pid"]) }
    }
    func name(_ j: JSON) -> String {
      "#\(j["id"]) \(j["label"].truthy ? j["label"].jsText : j["type"].jsText) (\(j["state"].jsText)\(j["project"].truthy ? ", \(j["project"].jsText)" : ""))"
    }
    var now = live()
    if now.isEmpty { return line("jobs: none running") }
    for j in now { line("job \(name(j))") }
    if dry { return line("would wait for \(plural(now.count, "job"))") }
    if force { return line("not waiting for \(plural(now.count, "job")) (--force)") }
    line("waiting for \(plural(now.count, "job")) to finish")
    let poll = max(0.05, Double(Env.get("HEADROOM_UNINSTALL_POLL") ?? "") ?? 1)
    while !now.isEmpty {
      usleep(useconds_t(poll * 1_000_000))
      let next = live()
      let had = Set(now.map { $0["id"].jsText }), has = Set(next.map { $0["id"].jsText })
      for j in now where !has.contains(j["id"].jsText) { line("job #\(j["id"]) finished") }
      for j in next where !had.contains(j["id"].jsText) { line("job \(name(j)) started") }
      if next.count != now.count && !next.isEmpty { line("waiting for \(plural(next.count, "job"))") }
      now = next
    }
    line("jobs: all finished")
  }

  func claudeBin() -> String? {
    let fm = FileManager.default
    if let b = Env.get("HEADROOM_CLAUDE_BIN") { return fm.isExecutableFile(atPath: b) ? b : nil }
    let dirs = (Env.get("PATH") ?? "").split(separator: ":").map(String.init)
      + [joinPath(home, ".local", "bin"), joinPath(home, ".claude", "local"), "/opt/homebrew/bin", "/usr/local/bin"]
    return dirs.map { joinPath($0, "claude") }.first { fm.isExecutableFile(atPath: $0) }
  }

  func plugin() {
    guard let bin = claudeBin() else { return }
    let listed = Native.run(bin, ["plugin", "list"], timeout: 30)
    guard listed.out.contains("headroom@headroom") else { return }
    for (args, what) in [(["plugin", "uninstall", "headroom@headroom"], "plugin headroom@headroom"), (["plugin", "marketplace", "remove", "headroom"], "marketplace headroom")] {
      if dry {
        removed(what)
        continue
      }
      let r = Native.run(bin, args, timeout: 60)
      if r.ok { removed(what) } else { failed("claude \(args.joined(separator: " ")): \(r.err ?? "")") }
    }
  }

  func ours(_ command: String) -> Bool {
    guard let dir = Self.script.exec(command)?[1] else { return false }
    let d = URL(fileURLWithPath: dir).standardizedFileURL.path
    if d == URL(fileURLWithPath: Paths.ROOT).standardizedFileURL.path { return true }
    return d.split(separator: "/").contains { part in
      let p = part.lowercased()
      return p.hasPrefix("headroom") || p == ".headroom"
    }
  }

  func strip(_ current: JSON) -> JSON {
    guard current["hooks"].isObject else { return current }
    var hooks = JSON.emptyObject
    for (event, groups) in current["hooks"].entries {
      guard groups.isArray else {
        hooks[event] = groups
        continue
      }
      let left = groups.array.filter { g in !g["hooks"].array.contains { ours($0["command"].asString ?? "") } }
      if !left.isEmpty { hooks[event] = .array(left) }
    }
    var out = current
    out["hooks"] = hooks
    return out
  }

  func hooks() {
    for agent in InstallCommand.AGENTS {
      let path = InstallCommand.file(agent, home)
      guard fileExists(path) else { continue }
      let old = readText(path) ?? ""
      var current: JSON = .emptyObject
      if !old.jsTrim.isEmpty {
        guard let j = try? JSON.parse(old), j.isObject else {
          failed("\(path) is not a JSON object, left unchanged")
          continue
        }
        current = j
      }
      let stripped = strip(current)
      var next = stripped
      if next["hooks"].isObject && next["hooks"].keys.isEmpty { next.remove("hooks") }
      let b = path + ".bak-headroom"
      let older = InstallCommand.backups(path).filter { $0 != b }.count
      if InstallCommand.dropsFile(agent, path, stripped: stripped, next: next) {
        let all = InstallCommand.backups(path).count
        if !dry {
          do { try InstallCommand.dropFile(path) } catch {
            failed("\(path): \(error.localizedDescription)")
            continue
          }
        }
        removed("\(path) (Headroom's, now empty)")
        if all > 0 { removed(plural(all, "backup") + " of \(path)") }
        continue
      }
      if next == current {
        let n = InstallCommand.collapse(path, dry: dry)
        kept("\(path) (no Headroom hooks)")
        if n > 0 { removed("\(plural(n, "older backup")) of \(path)") }
        continue
      }
      if !dry {
        do {
          try InstallCommand.backup(path)
          try InstallCommand.write(path, next.stringify(2) + "\n")
        } catch {
          failed("\(path): \(error)")
          continue
        }
      }
      removed("Headroom hooks from \(path)")
      line("\(dry ? "would keep" : "kept") backup \(b)")
      if older > 0 { removed("\(plural(older, "older backup")) of \(path)") }
    }
  }

  func brewPrefixes() -> [String] {
    (Env.get("HEADROOM_BREW_PREFIXES") ?? "/opt/homebrew:/usr/local").split(separator: ":").map(String.init)
  }

  func appDirs() -> [String] {
    if let d = Env.get("HEADROOM_APP_DIRS") { return d.split(separator: ":").map(String.init) }
    return login ? [joinPath(home, "Applications"), "/Applications"] : [joinPath(home, "Applications")]
  }

  static func appOf(_ path: String) -> String? {
    let p = real(path)
    guard let r = p.range(of: ".app/Contents/", options: .backwards) else { return nil }
    return String(p[..<r.lowerBound]) + ".app"
  }

  static func pids(_ app: String) -> [pid_t] {
    let n = proc_listallpids(nil, 0)
    guard n > 0 else { return [] }
    var buf = [pid_t](repeating: 0, count: Int(n) + 64)
    let got = proc_listallpids(&buf, Int32(buf.count * MemoryLayout<pid_t>.size))
    let inside = real(app) + "/Contents/MacOS/"
    var out: [pid_t] = []
    for pid in buf.prefix(Int(max(0, got))) where pid > 0 && pid != getpid() {
      var path = [CChar](repeating: 0, count: 4096)
      if proc_pidpath(pid, &path, UInt32(path.count)) > 0, String(cString: path).hasPrefix(inside) { out.append(pid) }
    }
    return out
  }

  static func plist(_ app: String) -> [String: Any] {
    guard let d = FileManager.default.contents(atPath: joinPath(app, "Contents", "Info.plist")),
          let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any] else { return [:] }
    return p
  }

  static func bundleId(_ app: String) -> String? { plist(app)["CFBundleIdentifier"] as? String }

  static func canUnregister(_ app: String) -> Bool { plist(app)["HeadroomUnregister"] as? Bool == true }

  func trash(_ path: String) throws -> String {
    if let t = Env.get("HEADROOM_TRASH") ?? (login ? nil : joinPath(home, ".Trash")) {
      try mkdirp(t)
      let name = basename(path), stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
      var dest = joinPath(t, name), n = 1
      while fileExists(dest) {
        n += 1
        dest = joinPath(t, ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
      }
      try FileManager.default.moveItem(atPath: path, toPath: dest)
      return dest
    }
    var out: NSURL?
    try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &out)
    return (out as URL?)?.path ?? "the Trash"
  }

  func quit(_ app: String, viaBundle: Bool) {
    if Self.pids(app).isEmpty { return }
    if dry { return line("would quit \(app)") }
    let running = Self.quit(app, viaBundle: viaBundle)
    if running.isEmpty { line("quit \(app)") } else { failed("\(app) still running: pid \(running.map(String.init).joined(separator: ", "))") }
  }

  static func quit(_ app: String, viaBundle: Bool) -> [pid_t] {
    var running = pids(app)
    if running.isEmpty { return [] }
    if viaBundle { _ = Native.run("/usr/bin/osascript", ["-e", "tell application id \"\(APP_ID)\" to quit"], timeout: 10) }
    for round in 0..<40 {
      running = pids(app)
      if running.isEmpty { break }
      if round == 20 { for p in running { kill(p, SIGTERM) } }
      usleep(250_000)
    }
    return running
  }

  func apps() {
    let selfApp = Self.appOf(Paths.SELF)
    let cask = brewPrefixes().contains { fileExists(joinPath($0, "Caskroom", "headroom")) }
    if !login && !dry { line("skipped Open at Login and quit: HOME is not the login home") }
    for rest in PlaceCommand.rests(joinPath(home, "Applications", "Headroom.app")) where remove(rest) { removed(rest) }
    for dir in appDirs() {
      let app = joinPath(dir, "Headroom.app")
      guard fileExists(app) else { continue }
      guard Self.bundleId(app) == Self.APP_ID else {
        kept("\(app) (not Headroom's)")
        continue
      }
      if cask && !Self.real(app).hasPrefix(Self.real(home) + "/") {
        kept("\(app) (Homebrew cask): run brew uninstall --cask headroom")
        continue
      }
      if let selfApp, Self.real(selfApp) == Self.real(app) {
        kept("\(app) (the app removes itself)")
        continue
      }
      if login {
        if Self.canUnregister(app) {
          if dry { removed("Open at Login for \(app)") } else {
            let r = Native.run(joinPath(app, "Contents", "MacOS", "Headroom"), ["--unregister"], timeout: 15)
            if r.ok { removed("Open at Login for \(app)") } else { failed("Open at Login for \(app): \(r.err ?? "")") }
          }
        } else {
          kept("Open at Login for \(app) (older app): System Settings > General > Login Items")
        }
        quit(app, viaBundle: selfApp == nil)
      }
      if dry {
        line("would move \(app) to the Trash")
        continue
      }
      do { line("moved \(app) to \(try trash(app))") } catch { failed("\(app): \(error.localizedDescription)") }
    }
    if !dry && fileExists(joinPath(home, "Applications")) && list(joinPath(home, "Applications")).filter({ $0 != ".DS_Store" && $0 != ".localized" }).isEmpty {
      _ = try? FileManager.default.removeItem(atPath: joinPath(home, "Applications"))
    }
  }

  func leftovers() {
    if login && !dry && Native.run("/usr/bin/defaults", ["delete", Self.APP_ID], timeout: 10).ok { removed("defaults \(Self.APP_ID)") }
    for sub in Self.LEFTOVERS {
      let dir = joinPath(home, "Library", sub)
      for name in list(dir) where name == Self.APP_ID || name.hasPrefix(Self.APP_ID + ".") {
        let p = joinPath(dir, name)
        if remove(p) { removed(p) }
      }
    }
  }

  func cli() {
    let fm = FileManager.default
    let bin = joinPath(home, ".local", "bin"), link = joinPath(bin, "headroom")
    if !dry { PlaceCommand.clearLinks(link) }
    if let to = try? fm.destinationOfSymbolicLink(atPath: link) {
      if to.contains("/.headroom/") || to.contains("/Headroom.app/") {
        if remove(link) { removed(link) }
      } else {
        kept("\(link) (points at \(to))")
      }
    } else if fileExists(link) {
      kept("\(link) (not a link)")
    }
    if !dry {
      for d in [bin, joinPath(home, ".local")] where fileExists(d) && list(d).isEmpty { _ = try? fm.removeItem(atPath: d) }
    }
    let dest = joinPath(home, ".headroom")
    if fileExists(dest), remove(dest) { removed(dest) }
    for p in brewPrefixes() where fileExists(joinPath(p, "Cellar", "headroom")) {
      kept("\(joinPath(p, "bin", "headroom")) (Homebrew): run brew uninstall headroom")
    }
  }

  func data() {
    let dir = Paths.stateDir()
    if purge {
      if fileExists(dir), remove(dir) { removed(dir) }
      if login || Env.get("HEADROOM_TMP_ROOT") != nil {
        let tmp = Store.tmpRoot()
        if fileExists(tmp), remove(tmp) { removed(tmp) }
      }
    } else if fileExists(dir) {
      kept("\(dir) (history; --purge deletes it)")
    }
  }
}
