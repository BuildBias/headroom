import Foundation
import Testing
import HeadroomCore

@Suite struct UninstallTests {
  struct Fake {
    let root: String
    var home: String { root + "/home" }
    var trash: String { root + "/trash" }
    var apps: String { root + "/apps" }
    var data: String { home + "/Library/Application Support/Headroom" }
    var settings: String { home + "/.claude/settings.json" }
    var codex: String { home + "/.codex/hooks.json" }
    var env: [String: String] {
      [
        "HOME": home, "HEADROOM_STATE": "", "HEADROOM_CONFIG": "", "HEADROOM_TRASH": trash, "HEADROOM_TMP_ROOT": root + "/tmp-root",
        "HEADROOM_APP_DIRS": "\(home)/Applications:\(apps)", "HEADROOM_BREW_PREFIXES": root + "/brew", "HEADROOM_CLAUDE_BIN": root + "/no-claude",
        "HEADROOM_UNINSTALL_POLL": "0.2",
      ]
    }

    init() throws {
      root = NSTemporaryDirectory() + "headroom-uninstall-" + UUID().uuidString
      try mkdirp(root + "/home/.claude")
      try mkdirp(root + "/home/.codex")
    }

    func clean() { try? FileManager.default.removeItem(atPath: root) }
  }

  static let OTHER = #"{"model":"x","hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo other"}]}]}}"#

  static func run(_ args: [String], _ env: [String: String]) throws -> HeadroomTests.Out {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: builtBinary)
    p.arguments = args
    var all = ProcessInfo.processInfo.environment
    for (k, v) in env { all[k] = v }
    p.environment = all
    p.currentDirectoryURL = URL(fileURLWithPath: env["HOME"] ?? NSTemporaryDirectory())
    let o = Pipe(), e = Pipe()
    p.standardOutput = o
    p.standardError = e
    p.standardInput = FileHandle.nullDevice
    try p.run()
    let out = o.fileHandleForReading.readDataToEndOfFile(), err = e.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return HeadroomTests.Out(code: p.terminationStatus, stdout: String(decoding: out, as: UTF8.self), stderr: String(decoding: err, as: UTF8.self))
  }

  static func app(_ dir: String, id: String = "com.buildbias.headroom") throws {
    try mkdirp(dir + "/Headroom.app/Contents/MacOS")
    let plist = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id], format: .xml, options: 0)
    try plist.write(to: URL(fileURLWithPath: dir + "/Headroom.app/Contents/Info.plist"))
    try writeText(dir + "/Headroom.app/Contents/MacOS/Headroom", "fake")
  }

  static func snapshot(_ dir: String) -> [String: String] {
    var out: [String: String] = [:]
    let fm = FileManager.default
    guard let e = fm.enumerator(atPath: dir) else { return out }
    for case let rel as String in e {
      let p = dir + "/" + rel
      if let to = try? fm.destinationOfSymbolicLink(atPath: p) { out[rel] = "-> " + to; continue }
      var isDir: ObjCBool = false
      fm.fileExists(atPath: p, isDirectory: &isDir)
      out[rel] = isDir.boolValue ? "/" : (fm.contents(atPath: p).map { String(decoding: $0, as: UTF8.self) } ?? "?")
    }
    return out
  }

  static func files(_ dir: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).sorted() }

  static func full(_ f: Fake) throws {
    try writeText(f.settings, OTHER)
    let i = try run(["install"], f.env)
    #expect(i.code == 0, "\(i.stderr)")
    for d in ["20261201-000000", "20261202-000000", "20261203-000000"] { try writeText(f.settings + ".bak-headroom-" + d, OTHER) }
    try app(f.home + "/Applications")
    try app(f.apps, id: "com.example.other")
    for p in ["Library/Caches/com.buildbias.headroom", "Library/HTTPStorages/com.buildbias.headroom", "Library/WebKit/com.buildbias.headroom/x",
              "Library/Saved Application State/com.buildbias.headroom.savedState", "Library/Caches/com.example.other", "Library/Preferences", ".headroom/bin", ".local/bin"] {
      try mkdirp(f.home + "/" + p)
    }
    try writeText(f.home + "/Library/Preferences/com.buildbias.headroom.plist", "plist")
    try writeText(f.home + "/Library/HTTPStorages/com.buildbias.headroom.binarycookies", "c")
    try writeText(f.home + "/.headroom/bin/headroom", "bin")
    try FileManager.default.createSymbolicLink(atPath: f.home + "/.local/bin/headroom", withDestinationPath: f.home + "/.headroom/bin/headroom")
    try FileManager.default.createSymbolicLink(atPath: f.home + "/.local/bin/other", withDestinationPath: "/usr/bin/true")
    try mkdirp(f.data)
    try writeText(f.data + "/notes.txt", "history")
  }

  @Test("uninstall --all: dry run changes nothing; then hooks, backups, app, leftovers, CLI go and data stays") func all() throws {
    let f = try Fake()
    defer { f.clean() }
    try Self.full(f)
    #expect(Self.files(f.home + "/.claude") == ["settings.json", "settings.json.bak-headroom", "settings.json.bak-headroom-20261201-000000", "settings.json.bak-headroom-20261202-000000", "settings.json.bak-headroom-20261203-000000"])
    #expect(try JSON.parse(readText(f.data + "/installed.json") ?? "")["created"] == JSON([f.codex]))
    let before = Self.snapshot(f.root)
    let dry = try Self.run(["uninstall", "--all", "--dry-run"], f.env)
    #expect(dry.code == 0, "\(dry.stderr)")
    #expect(Self.snapshot(f.root) == before)
    #expect(dry.stdout.contains("would remove Headroom hooks from \(f.settings)"))
    #expect(dry.stdout.contains("would move \(f.home)/Applications/Headroom.app to the Trash"))
    #expect(dry.stdout.hasSuffix("dry run: nothing changed\n"))
    let r = try Self.run(["uninstall", "--all", "--yes"], f.env)
    #expect(r.code == 0, "\(r.stdout)\(r.stderr)")
    #expect(try JSON.parse(readText(f.settings) ?? "") == JSON.parse(Self.OTHER))
    #expect(Self.files(f.home + "/.claude") == ["settings.json", "settings.json.bak-headroom"])
    #expect(r.stdout.contains("removed 3 older backups of \(f.settings)"))
    #expect(!fileExists(f.codex) && Self.files(f.home + "/.codex") == [])
    #expect(r.stdout.contains("removed \(f.codex) (Headroom's, now empty)"))
    #expect(Self.files(f.trash) == ["Headroom.app"])
    #expect(!fileExists(f.home + "/Applications"))
    #expect(fileExists(f.apps + "/Headroom.app") && r.stdout.contains("kept \(f.apps)/Headroom.app (not Headroom's)"))
    #expect(Self.files(f.home + "/Library/Caches") == ["com.example.other"])
    for d in ["Preferences", "HTTPStorages", "WebKit", "Saved Application State"] { #expect(Self.files(f.home + "/Library/" + d) == [], "\(d)") }
    #expect(!fileExists(f.home + "/.headroom"))
    #expect(Self.files(f.home + "/.local/bin") == ["other"])
    #expect(Self.files(f.data) == ["notes.txt"])
    #expect(r.stdout.contains("kept \(f.data) (history; --purge deletes it)"))
    #expect(r.stdout.hasSuffix("done\n"))
    let p = try Self.run(["uninstall", "--all", "--yes", "--purge"], f.env)
    #expect(p.code == 0 && !fileExists(f.data) && p.stdout.contains("removed \(f.data)"), "\(p.stdout)")
    #expect(p.stdout.contains("kept \(f.settings) (no Headroom hooks)"))
    #expect(Self.files(f.home + "/.claude") == ["settings.json", "settings.json.bak-headroom"])
  }

  @Test("uninstall --all waits for running jobs, one line per change; --force does not wait") func waits() throws {
    let f = try Fake()
    defer { f.clean() }
    func spawn(_ secs: String) throws -> Double {
      let p = Process()
      p.executableURL = URL(fileURLWithPath: "/bin/sh")
      p.arguments = ["-c", "sleep \(secs) >/dev/null 2>&1 & echo $!"]
      let o = Pipe()
      p.standardOutput = o
      try p.run()
      let pid = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).jsTrim
      p.waitUntilExit()
      return Double(pid) ?? 0
    }
    func job(_ pid: Double, _ label: String) throws {
      let db = try Store.open(f.data)
      defer { db.close() }
      let now = nowMs()
      try db.prepare("INSERT INTO jobs (state, type, heavy, label, project, pid, arrived_at, heartbeat) VALUES ('running', 'other', 0, ?, 'proj', ?, ?, ?)")
        .run(.string(label), .number(pid), .number(now), .number(now))
    }
    try job(try spawn("1.5"), "fake build")
    let dry = try Self.run(["uninstall", "--all", "--dry-run"], f.env)
    #expect(dry.stdout.contains("job #1 fake build (running, proj)\nwould wait for 1 job\n"), "\(dry.stdout)")
    let t0 = Date()
    let r = try Self.run(["uninstall", "--all", "--yes"], f.env)
    let took = Date().timeIntervalSince(t0)
    #expect(r.code == 0, "\(r.stderr)")
    #expect(r.stdout.contains("job #1 fake build (running, proj)\nwaiting for 1 job to finish\njob #1 finished\njobs: all finished\n"), "\(r.stdout)")
    #expect(took > 0.8)
    let long = try spawn("30")
    defer { kill(pid_t(long), SIGTERM) }
    try job(long, "long")
    let t1 = Date()
    let forced = try Self.run(["uninstall", "--all", "--yes", "--force"], f.env)
    #expect(forced.stdout.contains("not waiting for 1 job (--force)"), "\(forced.stdout)")
    #expect(Date().timeIntervalSince(t1) < 10)
    #expect(Store.alive(.number(long)))
  }

  @Test("uninstall --all removes the plugin through claude when listed; skips quietly without claude") func plugin() throws {
    let f = try Fake()
    defer { f.clean() }
    let bin = f.root + "/claude", log = f.root + "/claude.log"
    try writeText(bin, "#!/bin/sh\necho \"$*\" >> \"\(log)\"\nif [ \"$1 $2\" = \"plugin list\" ]; then echo \"  headroom@headroom  enabled\"; fi\n")
    chmod(bin, 0o755)
    var env = f.env
    env["HEADROOM_CLAUDE_BIN"] = bin
    let r = try Self.run(["uninstall", "--all", "--yes"], env)
    #expect(r.code == 0, "\(r.stdout)")
    #expect(readText(log) == "plugin list\nplugin uninstall headroom@headroom\nplugin marketplace remove headroom\n")
    #expect(r.stdout.contains("removed plugin headroom@headroom\nremoved marketplace headroom\n"))
    try writeText(bin, "#!/bin/sh\necho \"$*\" >> \"\(log)\"\n")
    try writeText(log, "")
    let none = try Self.run(["uninstall", "--all", "--yes"], env)
    #expect(readText(log) == "plugin list\n" && !none.stdout.contains("plugin"))
    let missing = try Self.run(["uninstall", "--all", "--yes"], f.env)
    #expect(missing.code == 0 && !missing.stdout.contains("plugin") && missing.stderr.isEmpty)
  }

  @Test("uninstall --all drops empty hooks objects; a Codex file of unknown origin goes only when it holds nothing but empty hooks") func emptyHooks() throws {
    let f = try Fake()
    defer { f.clean() }
    try writeText(f.settings, #"{ "hooks" : { } }"#)
    try writeText(f.codex, "{\n  \"hooks\" :\n {}\n}\n")
    let r = try Self.run(["uninstall", "--all", "--yes"], f.env)
    #expect(r.code == 0, "\(r.stdout)")
    #expect(readText(f.settings) == "{}\n")
    #expect(!fileExists(f.codex))
    try writeText(f.codex, #"{"hooks":{},"x":1}"#)
    _ = try Self.run(["uninstall", "--all", "--yes"], f.env)
    #expect(try JSON.parse(readText(f.codex) ?? "") == ["x": 1])
    let gate = #"{"hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"sh \"/opt/Gate/hooks/pretool.sh\""}]}]}}"#
    try writeText(f.codex, gate)
    _ = try Self.run(["uninstall", "--all", "--yes"], f.env)
    #expect(readText(f.codex) == gate)
  }

  @Test("uninstall --all needs --yes without a terminal and rejects unknown options") func confirm() throws {
    let f = try Fake()
    defer { f.clean() }
    try writeText(f.settings, Self.OTHER)
    let r = try Self.run(["uninstall", "--all"], f.env)
    #expect(r.code == 2 && r.stderr.contains("pass --yes"))
    #expect(try Self.run(["uninstall", "--all", "--claude"], f.env).code == 2)
    #expect(readText(f.settings) == Self.OTHER)
  }
}
