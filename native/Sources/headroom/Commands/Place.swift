import Foundation
import HeadroomCore

enum PlaceCommand {
  typealias Part = (from: String, to: String)
  static let fm = FileManager.default
  static let NEW = ".new-\(getpid())"
  static let PROGRAMS = ["bin/headroom", "Headroom.app/Contents/MacOS/Headroom", "Headroom.app/Contents/Helpers/headroom"]
  static let FILES = ["Headroom.app/Contents/Info.plist"]
    + ["pretool.sh", "session-start.sh", "event.sh", "tell.sh"].flatMap { ["hooks/\($0)", "Headroom.app/Contents/Resources/hooks/\($0)"] }

  static func run(_ c: CLI) throws {
    let plugin = c.opt("--plugin")
    guard let src = c.flags.first, c.flags.count == (plugin == nil ? 1 : 3) else {
      return c.fail("usage: headroom place <unpacked release> [--plugin <folder>]")
    }
    if let part = PROGRAMS.first(where: { !fm.isExecutableFile(atPath: joinPath(src, $0)) }) ?? FILES.first(where: { !fileExists(joinPath(src, $0)) }) {
      return c.fail("release is missing \(part)")
    }
    let home = Paths.home(), app = joinPath(home, "Applications", "Headroom.app")
    let turn = open(home, O_RDONLY | O_CLOEXEC)
    flock(turn, LOCK_EX)
    defer { close(turn) }
    if let plugin { try fill(plugin, src, app, c) } else { try install(src, home, app, c) }
  }

  static func install(_ src: String, _ home: String, _ app: String, _ c: CLI) throws {
    let dest = joinPath(home, ".headroom")
    let parts = ["bin", "hooks", "LICENSE", "README.md"].map { (from: joinPath(src, $0), to: joinPath(dest, $0)) }.filter { fileExists($0.from) }
    try put(parts + [(joinPath(src, "Headroom.app"), app)], starting: joinPath(dest, "bin" + NEW, "headroom")) { fresh in
      guard fresh.contains(app), Env.get("HEADROOM_NO_OPEN") == nil else { return }
      let u = UninstallCommand(c)
      for dir in u.appDirs() { _ = UninstallCommand.quit(joinPath(dir, "Headroom.app"), viaBundle: u.login) }
    }
    say(c, "installed \(dest)/bin/headroom")
    try link(joinPath(home, ".local", "bin"), joinPath(dest, "bin", "headroom"), c)
    say(c, "installed \(app)")
    if fileExists("/Applications/Headroom.app") { say(c, "older copy: /Applications/Headroom.app; remove it") }
    start(app, c)
  }

  static func fill(_ plugin: String, _ src: String, _ app: String, _ c: CLI) throws {
    let bin = joinPath(plugin, "bin", "headroom"), mark = joinPath(plugin, ".app-fetched")
    let wanted = !fileExists(mark) && !UninstallCommand(c).appDirs().contains { fileExists(joinPath($0, "Headroom.app")) }
    try put((fm.isExecutableFile(atPath: bin) ? [] : [(joinPath(src, "bin", "headroom"), bin)]) + (wanted ? [(joinPath(src, "Headroom.app"), app)] : []), starting: bin + NEW)
    try writeText(mark, "")
    if wanted { start(app, c) }
  }

  static func put(_ parts: [Part], starting program: String, ready: ([String]) -> Void = { _ in }) throws {
    for p in parts { clear(p.to) }
    let fresh = parts.filter { !same($0.from, $0.to) }
    var took = 0.0
    do {
      for p in fresh {
        try mkdirp((p.to as NSString).deletingLastPathComponent)
        try fm.copyItem(atPath: p.from, toPath: p.to + NEW)
      }
      if fileExists(program) {
        let t = nowMs()
        guard Native.run(program, ["--help"], timeout: 30).ok else { throw JSONError(message: "the new program does not start") }
        took = max(0, nowMs() - t)
      }
    } catch {
      for p in fresh { clear(p.to) }
      throw JSONError(message: "nothing installed: \((error as? JSONError)?.message ?? error.localizedDescription)")
    }
    ready(fresh.map(\.to))
    for p in fresh { try swap(p.to) }
    usleep(useconds_t(took * 1000))
    for p in fresh { clear(p.to) }
  }

  static func rests(_ to: String) -> [String] {
    let dir = (to as NSString).deletingLastPathComponent, name = basename(to)
    return ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { $0 == name + ".new" || $0 == name + ".old" || $0.hasPrefix(name + ".new-") }.map { joinPath(dir, $0) }
  }

  static func clear(_ to: String) { for p in rests(to) { try? fm.removeItem(atPath: p) } }

  static func clearLinks(_ to: String) { for p in rests(to) where (try? fm.destinationOfSymbolicLink(atPath: p)) != nil { try? fm.removeItem(atPath: p) } }

  static func swap(_ to: String) throws {
    let new = to + NEW
    if renamex_np(new, to, UInt32(RENAME_SWAP)) == 0 { return }
    if errno == ENOTSUP { rename(to, to + ".old") }
    guard rename(new, to) == 0 else { throw JSONError(message: "cannot replace \(to): \(String(cString: strerror(errno)))") }
  }

  static func mode(_ path: String) -> mode_t {
    var s = stat()
    return lstat(path, &s) == 0 ? s.st_mode : 0
  }

  static func same(_ a: String, _ b: String) -> Bool {
    mode(a) == mode(b) && fm.contentsEqual(atPath: a, andPath: b)
      && (fm.subpaths(atPath: a) ?? []).allSatisfy { mode(joinPath(a, $0)) == mode(joinPath(b, $0)) }
  }

  static func link(_ dir: String, _ to: String, _ c: CLI) throws {
    let link = joinPath(dir, "headroom"), now = try? fm.destinationOfSymbolicLink(atPath: link)
    if now == nil && fileExists(link) {
      say(c, "\(link) exists, not linked")
    } else {
      clearLinks(link)
      if now != to {
        try mkdirp(dir)
        try fm.createSymbolicLink(atPath: link + NEW, withDestinationPath: to)
        guard rename(link + NEW, link) == 0 else { throw JSONError(message: "cannot link \(link)") }
      }
      say(c, "linked \(link)")
    }
    if !(Env.get("PATH") ?? "").split(separator: ":").contains(Substring(dir)) {
      say(c, "add to PATH: echo 'export PATH=\"$HOME/.local/bin:$PATH\"' >> ~/.zshrc")
    }
  }

  static func start(_ app: String, _ c: CLI) {
    guard Env.get("HEADROOM_NO_OPEN") == nil else { return }
    say(c, Native.run("/usr/bin/open", [app], timeout: 30).ok ? "opened Headroom in the menu bar" : "open failed: \(app)")
  }

  static func say(_ c: CLI, _ text: String) { c.out("headroom: \(text)") }
}
