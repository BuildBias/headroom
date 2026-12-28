import Foundation
import Testing
import HeadroomCore

@Suite struct PlaceTests {
  static let ROOT = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
  static let fm = FileManager.default

  struct Mac {
    let root: String
    var home: String { root + "/home" }
    var app: String { home + "/Applications/Headroom.app" }
    var dest: String { home + "/.headroom" }
    var link: String { home + "/.local/bin/headroom" }
    var env: [String: String] {
      ["HOME": home, "HEADROOM_STATE": root + "/state", "HEADROOM_CONFIG": "", "HEADROOM_NO_OPEN": "1", "HEADROOM_NO_FETCH": "", "HEADROOM_ROOT": "",
       "HEADROOM_TRASH": root + "/trash", "HEADROOM_BREW_PREFIXES": root + "/brew", "HEADROOM_CLAUDE_BIN": root + "/no-claude",
       "HEADROOM_APP_DIRS": home + "/Applications", "HEADROOM_TMP_ROOT": root + "/tmp-root"]
    }

    init() throws {
      root = URL(fileURLWithPath: NSTemporaryDirectory()).path + "/headroom-place-" + UUID().uuidString
      try mkdirp(home + "/.claude")
    }

    func clean() { try? fm.removeItem(atPath: root) }

    func release(_ v: String, program: String? = nil) throws -> String {
      let at = root + "/x/headroom-\(v)", inside = at + "/Headroom.app/Contents"
      for d in [at + "/bin", inside + "/MacOS", inside + "/Helpers", inside + "/Resources"] { try mkdirp(d) }
      try PlaceTests.program(inside + "/MacOS/Headroom", v)
      if let program { try fm.copyItem(atPath: program, toPath: inside + "/Helpers/headroom") } else { try PlaceTests.program(inside + "/Helpers/headroom", v) }
      try fm.linkItem(atPath: inside + "/Helpers/headroom", toPath: at + "/bin/headroom")
      try writeText(inside + "/Info.plist", "<plist><dict><key>CFBundleIdentifier</key><string>com.buildbias.headroom</string><key>v</key><string>\(v)</string></dict></plist>")
      for d in [at + "/hooks", inside + "/Resources/hooks"] {
        try fm.copyItem(atPath: PlaceTests.ROOT + "/hooks", toPath: d)
        try writeText(d + "/version", v)
      }
      try fm.copyItem(atPath: PlaceTests.ROOT + "/install.sh", toPath: inside + "/Resources/install.sh")
      try writeText(at + "/README.md", v)
      return at
    }

    func pack(_ v: String) throws -> String {
      let tar = root + "/headroom-\(v)-macos.tar.gz"
      #expect(Native.run("/usr/bin/tar", ["-czf", tar, "-C", root + "/x", "headroom-\(v)"], timeout: 60).ok)
      let sum = Native.run("/usr/bin/shasum", ["-a", "256", tar], timeout: 60).out
      try writeText(tar + ".sha256", sum)
      return tar
    }

    func versions() -> [String?] { [readText(dest + "/bin/headroom"), readText(app + "/Contents/Helpers/headroom")].map { $0?.components(separatedBy: "echo ").last?.jsTrim } + [readText(dest + "/hooks/version"), readText(dest + "/README.md")] }

    func inodes() -> [String] { [dest + "/bin", dest + "/bin/headroom", dest + "/hooks", dest + "/README.md", app, link].map(PlaceTests.inode) }

    func leftovers() -> [String] { (fm.enumerator(atPath: home)?.compactMap { $0 as? String } ?? []).filter { $0.contains(".new") || $0.contains(".old") } }
  }

  static func program(_ path: String, _ v: String) throws {
    try writeText(path, "#!/bin/sh\necho \(v)\n")
    chmod(path, 0o755)
  }

  static func inode(_ path: String) -> String {
    var s = stat()
    return lstat(path, &s) == 0 ? "\(s.st_ino)" : "none"
  }

  static func sh(_ args: [String], _ env: [String: String]) -> (ok: Bool, out: String) {
    let r = Native.run("/usr/bin/env", env.map { "\($0)=\($1)" } + ["/bin/sh"] + args, timeout: HOOK_LIMIT_S)
    return (r.ok, r.out + (r.err ?? ""))
  }

  @Test("place: fresh, again without a change, then a new version; nothing beside it stays") func versions() throws {
    let m = try Mac()
    defer { m.clean() }
    let one = try m.release("1.0.0"), two = try m.release("2.0.0")
    let r = try UninstallTests.run(["place", one], m.env)
    #expect(r.code == 0, "\(r.stderr)")
    #expect(r.stdout.contains("headroom: installed \(m.dest)/bin/headroom\nheadroom: linked \(m.link)\n"), "\(r.stdout)")
    #expect(m.versions() == ["1.0.0", "1.0.0", "1.0.0", "1.0.0"])
    #expect(try Self.fm.destinationOfSymbolicLink(atPath: m.link) == m.dest + "/bin/headroom")
    let was = m.inodes()
    #expect(try UninstallTests.run(["place", one], m.env).code == 0)
    #expect(m.inodes() == was)
    chmod(m.dest + "/bin/headroom", 0o644)
    #expect(try UninstallTests.run(["place", one], m.env).code == 0)
    #expect(Self.fm.isExecutableFile(atPath: m.dest + "/bin/headroom"))
    try writeText(m.dest + "/headroom.config.json", "{}")
    #expect(try UninstallTests.run(["place", two], m.env).code == 0)
    #expect(m.versions() == ["2.0.0", "2.0.0", "2.0.0", "2.0.0"])
    #expect(m.leftovers() == [] && fileExists(m.dest + "/headroom.config.json"))
  }

  @Test("place finishes what a stopped run left; an incomplete release changes nothing") func stopped() throws {
    let m = try Mac()
    defer { m.clean() }
    let one = try m.release("1.0.0"), two = try m.release("2.0.0")
    #expect(try UninstallTests.run(["place", one], m.env).code == 0)
    for p in [m.dest + "/bin.new", m.dest + "/hooks.old", m.app + ".new-123/Contents"] { try mkdirp(p) }
    try writeText(m.dest + "/README.md.new", "half")
    try writeText(m.link + ".old", "someone else's")
    try Self.fm.createSymbolicLink(atPath: m.link + ".new-123", withDestinationPath: "/nowhere")
    try Self.fm.removeItem(atPath: m.dest + "/bin")
    #expect(try UninstallTests.run(["place", two], m.env).code == 0)
    #expect(m.versions() == ["2.0.0", "2.0.0", "2.0.0", "2.0.0"] && m.leftovers() == [".local/bin/headroom.old"])
    try Self.program(one + "/bin/headroom", "1.0.0; exit 1")
    let broken = try UninstallTests.run(["place", one], m.env)
    #expect(broken.code == 1 && broken.stderr == "headroom: nothing installed: the new program does not start\n", "\(broken.stderr)")
    #expect(m.versions() == ["2.0.0", "2.0.0", "2.0.0", "2.0.0"] && m.leftovers() == [".local/bin/headroom.old"])
    let was = m.inodes()
    for part in ["hooks/tell.sh", "Headroom.app/Contents/MacOS/Headroom", "bin/headroom"] {
      try Self.fm.removeItem(atPath: one + "/" + part)
      let r = try UninstallTests.run(["place", one], m.env)
      #expect(r.code == 2 && r.stderr == "headroom: release is missing \(part)\n", "\(r.stderr)")
    }
    #expect(try UninstallTests.run(["place"], m.env).code == 2)
    #expect(m.inodes() == was)
  }

  @Test("place leaves a command of someone else and says so; a link to elsewhere becomes ours") func links() throws {
    let m = try Mac()
    defer { m.clean() }
    let one = try m.release("1.0.0")
    try mkdirp(m.home + "/.local/bin")
    try writeText(m.link, "mine")
    let r = try UninstallTests.run(["place", one], m.env)
    #expect(r.code == 0 && r.stdout.contains("\(m.link) exists, not linked") && readText(m.link) == "mine")
    try Self.fm.removeItem(atPath: m.link)
    try Self.fm.createSymbolicLink(atPath: m.link, withDestinationPath: "/nowhere")
    #expect(try UninstallTests.run(["place", one], m.env).code == 0)
    #expect(try Self.fm.destinationOfSymbolicLink(atPath: m.link) == m.dest + "/bin/headroom")
  }

  @Test("install.sh --from and the download place the same; uninstall takes all of it") func installer() throws {
    let m = try Mac()
    defer { m.clean() }
    let src = try m.release("9.0.0", program: builtBinary), tar = try m.pack("9.0.0")
    try mkdirp(m.root + "/api/repos/BuildBias/headroom/releases")
    try writeText(m.root + "/api/repos/BuildBias/headroom/releases/latest", #"{"tag_name":"v9.0.0","assets":[{"browser_download_url":"file://\#(tar)"},{"browser_download_url":"file://\#(tar).sha256"}]}"#)
    var env = m.env
    env["HEADROOM_API"] = "file://" + m.root + "/api"
    let sum = readText(tar + ".sha256") ?? ""
    try writeText(tar + ".sha256", String(repeating: "0", count: 64))
    let bad = Self.sh([Self.ROOT + "/install.sh"], env)
    #expect(!bad.ok && !fileExists(m.dest), "\(bad.out)")
    try writeText(tar + ".sha256", sum)
    let r = Self.sh([Self.ROOT + "/install.sh"], env)
    #expect(r.ok && r.out.contains("headroom: done; start a new agent session"), "\(r.out)")
    #expect(Native.run("/usr/bin/cmp", [m.dest + "/bin/headroom", builtBinary]).ok)
    let settings = readText(m.home + "/.claude/settings.json") ?? "", was = m.inodes()
    #expect(settings.contains("/.headroom/hooks/pretool.sh"))
    let again = Self.sh([src + "/Headroom.app/Contents/Resources/install.sh", "--from", src], env)
    #expect(again.ok && m.inodes() == was, "\(again.out)")
    #expect(readText(m.home + "/.claude/settings.json") == settings)
    try mkdirp(m.app + ".new")
    let gone = Self.sh([Self.ROOT + "/install.sh", "--uninstall", "--yes"], env)
    #expect(gone.ok, "\(gone.out)")
    #expect(!fileExists(m.dest) && !fileExists(m.home + "/Applications") && !fileExists(m.home + "/.local"))
    #expect(readText(m.home + "/.claude/settings.json") == "{}\n")
  }

  @Test("the plugin fetch fills its bin and brings the app once") func fetch() throws {
    let m = try Mac()
    defer { m.clean() }
    let plugin = m.root + "/plugin", fetch = plugin + "/packaging/fetch-bin.sh"
    try mkdirp(plugin + "/.claude-plugin")
    try mkdirp(plugin + "/packaging")
    try writeText(plugin + "/.claude-plugin/plugin.json", #"{ "version": "9.0.0" }"#)
    try Self.fm.copyItem(atPath: Self.ROOT + "/packaging/fetch-bin.sh", toPath: fetch)
    _ = try m.release("9.0.0", program: builtBinary)
    let tar = try m.pack("9.0.0")
    try mkdirp(m.root + "/dl/v9.0.0")
    for end in ["", ".sha256"] { try Self.fm.moveItem(atPath: tar + end, toPath: m.root + "/dl/v9.0.0/" + basename(tar) + end) }
    var env = m.env
    env["HEADROOM_DOWNLOAD"] = "file://" + m.root + "/dl"
    let r = Self.sh([fetch], env)
    #expect(r.ok, "\(r.out)")
    #expect(Self.fm.isExecutableFile(atPath: plugin + "/bin/headroom") && fileExists(plugin + "/.app-fetched") && !fileExists(plugin + "/.fetch-lock"))
    #expect(!fileExists(m.dest) && !fileExists(m.link))
    if !fileExists("/Applications/Headroom.app") { #expect(fileExists(m.app + "/Contents/Info.plist")) }
    try? Self.fm.removeItem(atPath: m.app)
    try Self.fm.removeItem(atPath: plugin + "/bin")
    #expect(Self.sh([fetch], env).ok)
    #expect(Self.fm.isExecutableFile(atPath: plugin + "/bin/headroom") && !fileExists(m.app))
  }
}
