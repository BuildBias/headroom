import Foundation
import Testing
import HeadroomCore

@Suite struct KeeperProcessTests {
  typealias Env = HeadroomTests.RunEnv

  static func with(_ config: String = "{}", _ body: (Env) throws -> Void) throws {
    var r = try HeadroomTests.runEnv()
    try writeText(r.dir + "/config.json", config)
    r.env["HEADROOM_CONFIG"] = r.dir + "/config.json"
    defer {
      let pid = keeper(r)
      if let pid { kill(pid, SIGCONT) }
      try? FileManager.default.removeItem(atPath: r.dir)
      if let pid { #expect(until { kill(pid, 0) != 0 }, "the keeper leaves with its folder") }
      unlink(Wire.address(r.state))
    }
    try body(r)
  }

  static func until(_ seconds: Double = 15, _ yes: () throws -> Bool) rethrows -> Bool {
    let end = nowMs() + seconds * 1000
    while nowMs() < end {
      if try yes() { return true }
      usleep(10_000)
    }
    return false
  }

  static func keeper(_ r: Env) -> pid_t? { readText(r.state + "/keeper.lock").flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }.flatMap { kill($0, 0) == 0 ? $0 : nil } }

  static func jobs(_ r: Env) throws -> [JSON] {
    let db = try Store.open(r.state)
    defer { db.close() }
    return try db.prepare("SELECT * FROM jobs ORDER BY id").all()
  }

  static func state(_ r: Env, _ label: String) throws -> String? { try jobs(r).first { $0["label"].asString == label }?["state"].asString }

  @Test("a keeper killed again and again loses no run, records none twice and keeps the order") func killed() throws {
    try Self.with(#"{"queue":{"maxHeavy":1,"sampleSeconds":0.2}}"#) { r in
      #expect(try r.run(["notes"]).code == 0)
      let runs = try (0..<8).map { n in try r.start(["run", "--type", "bench", "--label", "n\(n)", "--", "sh", "-c", "echo \(n) >> \(r.dir)/order; sleep 0.3; exit \(n)"]) }
      var deaths = 0
      while runs.contains(where: { $0.p.isRunning }) {
        usleep(useconds_t.random(in: 20_000...400_000))
        if deaths < 12, let pid = Self.keeper(r), kill(pid, SIGKILL) == 0 { deaths += 1 }
      }
      let texts = runs.map { $0.finish() }
      #expect(deaths > 3)
      #expect(runs.map(\.p.terminationStatus) == Array(0..<8), "\(texts)")
      #expect((readText(r.dir + "/order") ?? "").components(separatedBy: "\n").filter { !$0.isEmpty }.sorted() == (0..<8).map(String.init))
      #expect(try Self.until { try Self.jobs(r).isEmpty })
      let rows = try r.ledger()
      #expect(rows.map { $0["label"].jsText }.sorted() == (0..<8).map { "n\($0)" }, "\(texts)")
      #expect(rows.allSatisfy { $0["status"] == "done" })
      let spans = rows.map { (from: parseISO($0["started_at"].jsText)!, to: parseISO($0["started_at"].jsText)! + $0["duration_s"].jsNum * 1000) }.sorted { $0.from < $1.from }
      #expect(zip(spans, spans.dropFirst()).allSatisfy { $0.to <= $1.from + 5 }, "\(spans)")
    }
  }

  @Test("a stopped keeper: run says so and runs, the hook passes, notes gives up; a run it was told about is recorded when it goes on") func stopped() throws {
    try Self.with { r in
      #expect(try r.run(["run", "--label", "first", "--", "true"]).code == 0)
      let a = try r.start(["run", "--label", "open", "--", "sleep", "1.5"])
      #expect(try Self.until { try Self.jobs(r).contains { !$0["child_pid"].isNull } })
      let pid = try #require(Self.keeper(r))
      kill(pid, SIGSTOP)
      let b = try r.run(["run", "--", "sh", "-c", "echo out; exit 5"])
      #expect(b.code == 5 && b.stdout == "out\n")
      #expect(b.stderr == "headroom: not measuring this run (no answer from Headroom); running the command anyway\n")
      let h = try r.run(["hook"], input: HeadroomTests.hookInput("npm test", r.dir))
      #expect(h.code == 0 && h.stdout == "")
      let n = try r.run(["notes"])
      #expect(n.code == 1 && n.stderr == "headroom: no answer from Headroom\n")
      _ = a.finish()
      #expect(a.p.terminationStatus == 0)
      kill(pid, SIGCONT)
      #expect(try Self.until { try r.ledger().map { $0["label"].jsText } == ["first", "open"] })
      #expect(try Self.jobs(r).isEmpty)
    }
  }

  @Test("a keeper that stops while a run waits: the run starts by itself") func stoppedWaiting() throws {
    try Self.with(#"{"queue":{"maxHeavy":1}}"#) { r in
      let a = try r.start(["run", "--type", "bench", "--label", "a", "--", "sleep", "4"])
      #expect(try Self.until { try Self.state(r, "a") == "running" })
      let b = try r.start(["run", "--type", "bench", "--label", "b", "--", "sh", "-c", "exit 9"])
      #expect(try Self.until { try Self.state(r, "b") == "waiting" })
      let pid = try #require(Self.keeper(r)), t = nowMs()
      kill(pid, SIGSTOP)
      let text = b.finish()
      #expect(b.p.terminationStatus == 9 && nowMs() - t < 3000, "\(text)")
      #expect(text.hasSuffix("headroom: not measuring this run (no answer from Headroom); running the command anyway\n"), "\(text)")
      kill(pid, SIGCONT)
      _ = a.finish()
      #expect(try Self.until { try r.ledger().map { $0["label"].jsText } == ["a"] && Self.jobs(r).isEmpty })
    }
  }

  @Test("a killed run is recorded as lost once, a killed waiting run leaves the line and the next one starts") func clientKilled() throws {
    try Self.with(#"{"queue":{"maxHeavy":1}}"#) { r in
      let a = try r.start(["run", "--type", "bench", "--label", "a", "--", "sleep", "1"])
      #expect(try Self.until { try Self.jobs(r).contains { !$0["child_pid"].isNull } })
      let b = try r.start(["run", "--type", "bench", "--label", "b", "--", "true"])
      #expect(try Self.until { try Self.state(r, "b") == "waiting" })
      let c = try r.start(["run", "--type", "bench", "--label", "c", "--", "true"])
      #expect(try Self.until { try Self.state(r, "c") == "waiting" })
      kill(b.p.processIdentifier, SIGKILL)
      kill(a.p.processIdentifier, SIGKILL)
      _ = a.finish() + b.finish()
      let text = c.finish()
      #expect(c.p.terminationStatus == 0, "\(text)")
      #expect(try r.ledger().map { [$0["label"], $0["status"]] } == [["a", "lost"], ["c", "done"]])
    }
  }

  @Test("a sandboxed run without network runs its command, says so and starts no keeper") func sandboxed() throws {
    try Self.with { r in
      let args = ["-p", "(version 1)(allow default)(deny network*)", HeadroomTests.binary, "run", "--", "sh", "-c", "echo out; exit 6"]
      var started = false
      for _ in 0..<2 {
        let o = try HeadroomTests.exec(args, r.env, r.dir, exe: "/usr/bin/sandbox-exec")
        #expect(o.code == 6 && o.stdout == "out\n")
        #expect(o.stderr == "headroom: not measuring this run (this sandbox does not let it reach Headroom); running the command anyway\n", "\(o.stderr)")
        #expect(!started || Self.keeper(r) != nil)
        #expect(started || !fileExists(r.state + "/keeper.lock"))
        #expect(try r.run(["notes"]).code == 0)
        started = true
      }
    }
  }

  @Test("a state path longer than a socket address, and two state folders at once") func longPath() throws {
    try Self.with { r in
      let long = r.dir + "/" + String(repeating: "a", count: 90) + "/state", short = "/private/tmp/headroom-\(getpid())"
      defer { try? FileManager.default.removeItem(atPath: short) }
      for state in [long, short] {
        let o = try r.run(["run", "--", "sh", "-c", "exit 3"], ["HEADROOM_STATE": state])
        #expect(o.code == 3 && !o.stderr.contains("not measuring"), "\(o.stderr)")
      }
      #expect(!fileExists(long + "/keeper.sock") && fileExists(short + "/keeper.sock"))
      let pids = [long, short].compactMap { readText($0 + "/keeper.lock") }
      #expect(Set(pids).count == 2)
    }
  }

  @Test("a damaged database: the command runs and says why; once it is replaced the next run is measured") func damaged() throws {
    try Self.with { r in
      try mkdirp(r.state)
      try writeText(r.state + "/headroom.db", String(repeating: "no database ", count: 1000))
      let o = try r.run(["run", "--", "sh", "-c", "exit 4"])
      #expect(o.code == 4 && o.stderr.hasPrefix("headroom: not measuring this run (Headroom's state database could not be opened: "), "\(o.stderr)")
      try FileManager.default.removeItem(atPath: r.state + "/headroom.db")
      #expect(try r.run(["run", "--label", "one", "--", "true"]).code == 0)
      for f in ["headroom.db", "headroom.db-wal", "headroom.db-shm"] { try? FileManager.default.removeItem(atPath: r.state + "/" + f) }
      #expect(try r.run(["run", "--label", "two", "--", "true"]).code == 0)
      #expect(try r.ledger().map { $0["label"] } == ["two"])
    }
  }

  @Test("a keeper started by a niced command leaves with it, so nobody else waits on its low priority", .enabled(if: isNormalPriority, "this Mac runs the tests at another priority")) func niced() throws {
    try Self.with { r in
      #expect(try HeadroomTests.exec(["-n", "5", HeadroomTests.binary, "run", "--label", "a", "--", "true"], r.env, r.dir, exe: "/usr/bin/nice").code == 0)
      #expect(Self.until { Self.keeper(r) == nil })
      #expect(try r.run(["run", "--label", "b", "--", "true"]).code == 0)
      usleep(300_000)
      let pid = try #require(Self.keeper(r))
      #expect(getpriority(PRIO_PROCESS, id_t(pid)) == 0)
      #expect(try r.ledger().map { $0["label"] } == ["a", "b"])
    }
  }

  @Test("a keeper started by a niced watcher stays while only it watches, and leaves for one that can start a better one", .enabled(if: isNormalPriority, "this Mac runs the tests at another priority")) func nicedWatcher() throws {
    try Self.with { r in
      let address = try HeadroomTests.exec(["-n", "5", HeadroomTests.binary, "keep", "--address"], r.env, r.dir, exe: "/usr/bin/nice").stdout.jsTrim
      let watch = "import socket,sys,time; s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.sendall(b'{\"ask\":\"watch\",\"panel\":false,\"v\":2}\\n'); s.settimeout(4)\nwhile s.recv(1<<20): pass"
      let p = Process()
      p.executableURL = URL(fileURLWithPath: "/usr/bin/nice")
      p.arguments = ["-n", "5", "/usr/bin/python3", "-c", watch, address]
      p.standardError = FileHandle.nullDevice
      try p.run()
      let pid = try #require(Self.keeper(r))
      #expect(getpriority(PRIO_PROCESS, id_t(pid)) == getpriority(PRIO_PROCESS, 0) + 5)
      sleep(2)
      #expect(Self.keeper(r) == pid && p.isRunning)
      let better = Process()
      better.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
      better.arguments = ["-c", watch, address]
      better.standardError = FileHandle.nullDevice
      try better.run()
      #expect(Self.until { Self.keeper(r) == nil })
      p.terminate()
      better.terminate()
    }
  }

  @Test("a keeper started in the background works at normal priority, or leaves with its command", .enabled(if: isNormalPriority, "this Mac runs the tests at another priority"), arguments: [["-b"], ["-c", "utility"], ["-c", "background"]]) func background(_ how: [String]) throws {
    try Self.with { r in
      #expect(try HeadroomTests.exec(how + [HeadroomTests.binary, "run", "--label", "a", "--", "true"], r.env, r.dir, exe: "/usr/sbin/taskpolicy").code == 0)
      #expect(Self.until { Self.keeper(r).map { Serve.priority($0) == 31 } ?? true })
      #expect(try r.run(["run", "--label", "b", "--", "true"]).code == 0)
      let pid = try #require(Self.keeper(r))
      #expect(Serve.priority(pid) == 31)
      #expect(try r.ledger().map { $0["label"] } == ["a", "b"])
    }
  }

  @Test("a run whose stderr nobody reads any more still runs its command and is recorded") func brokenPipe() throws {
    try Self.with { r in
      let o = try HeadroomTests.exec(["-c", "{ \"$0\" run --label a -- sh -c 'sleep 0.3; exit 6'; echo $? > code; } 2>&1 | true", HeadroomTests.binary], r.env, r.dir, exe: "/bin/sh")
      #expect(o.code == 0)
      #expect(Self.until { readText(r.dir + "/code") == "6\n" })
      #expect(try r.ledger().map { [$0["label"], $0["exit_code"]] } == [["a", 6]])
    }
  }

  @Test("a replaced program: the keeper leaves when nobody waits, an open run joins the next one") func replaced() throws {
    try Self.with { r in
      let exe = r.dir + "/headroom"
      func place() throws {
        try FileManager.default.copyItem(atPath: HeadroomTests.binary, toPath: exe + ".new")
        rename(exe + ".new", exe)
      }
      try place()
      let p = Process()
      p.executableURL = URL(fileURLWithPath: exe)
      p.arguments = ["run", "--quiet", "--label", "open", "--", "sleep", "1.5"]
      p.environment = ProcessInfo.processInfo.environment.merging(r.env) { $1 }
      try p.run()
      #expect(try Self.until { try Self.jobs(r).contains { !$0["child_pid"].isNull } })
      let first = try #require(Self.keeper(r))
      try place()
      #expect(Self.until { Self.keeper(r).map { $0 != first } ?? false })
      p.waitUntilExit()
      #expect(p.terminationStatus == 0)
      #expect(try r.ledger().map { [$0["label"], $0["status"]] } == [["open", "done"]])
    }
  }
}
