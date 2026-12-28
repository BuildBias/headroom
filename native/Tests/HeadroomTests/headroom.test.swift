import Foundation
import Testing
import HeadroomCore

@Suite struct HeadroomTests {
  static let FAKE = #"""
{"readings":{"memory":{"totalBytes":8589934592,"freePercent":20,"pressureLevel":2,"swapUsedMB":5000.5,"swapTotalMB":6144,"swapouts":10,"pageouts":20},"cpu":{"cores":8,"performanceCores":4,"efficiencyCores":4,"load":[12.1,9,8],"perCore":1.51},"disk":{"freeBytes":11700000000,"totalBytes":245000000000,"freeGB":11.7,"usedPercent":95},"battery":{"present":true,"percent":15,"state":"discharging","source":"Battery Power","minutesRemaining":40},"thermal":{"speedLimit":80},"gpu":null,"network":{"defaultRoute":true,"interface":"en0","inBps":1500000,"outBps":250000},"processes":{"topMemory":[{"pid":1,"ppid":0,"pgid":1,"ageS":5,"cpuS":1,"pcpu":2,"rssMB":300,"name":"Google Chrome Helper (Renderer) with a long name","cpu":2}],"topCpu":[{"pid":2,"ppid":1,"pgid":2,"ageS":5,"cpuS":1,"pcpu":50.5,"rssMB":30,"name":"node","cpu":50.5}],"heavy":{"node":1,"cargo":0,"postgres":0,"chrome":1,"vm":0}},"leftovers":{"summary":"1 spinning (1.0 cores), 0 waiting loops, oldest 20m00s","spinningCount":1,"cores":1,"loopCount":0,"oldestS":1200,"longLived":[]}},"errors":{"gpu":"no GPU"}}
"""#

  static let NODE_STATUS = #"""
memory    8.6 GB, 20% free, pressure warning, swap 5001/6144 MB
cpu       8 cores (4P+4E), load 12.1 9 8, 1.51 per core
disk      11.7 GB free of 245.0 GB, 95% used
battery   15%, discharging, 0:40 left, Battery Power
thermal   CPU speed limited to 80%
network   default route via en0
gpu       unknown (no GPU)
net       ↓1.5 MB/s ↑0.3 MB/s
top mem   Google Chrome Helper (Rende… 300 MB
top cpu   node 50.5%
heavy     node 1, cargo 0, postgres 0, chrome 1, vm 0
leftovers 1 spinning (1.0 cores), 0 waiting loops, oldest 20m00s (headroom procs lists them)
headroom  0 running, 0 waiting
verdict   stop: battery 15% and discharging; memory 20% free; memory pressure warning; swap 5001 MB used; disk 11.7 GB free; load 12.1 on 8 cores; CPU speed limited to 80%; note: 1 process spinning for over 10 min (headroom procs)
"""#

  static let NODE_STATUS_JSON = #"""
{
  "readings": {
    "memory": {
      "totalBytes": 8589934592,
      "freePercent": 20,
      "pressureLevel": 2,
      "swapUsedMB": 5000.5,
      "swapTotalMB": 6144,
      "swapouts": 10,
      "pageouts": 20,
      "floorMB": 1393,
      "floorBasis": "17% of memory, no swap onset yet",
      "swapping": false,
      "swapWindowS": 10
    },
    "cpu": {
      "cores": 8,
      "performanceCores": 4,
      "efficiencyCores": 4,
      "load": [
        12.1,
        9,
        8
      ],
      "perCore": 1.51
    },
    "disk": {
      "freeBytes": 11700000000,
      "totalBytes": 245000000000,
      "freeGB": 11.7,
      "usedPercent": 95
    },
    "battery": {
      "present": true,
      "percent": 15,
      "state": "discharging",
      "source": "Battery Power",
      "minutesRemaining": 40
    },
    "thermal": {
      "speedLimit": 80
    },
    "gpu": null,
    "network": {
      "defaultRoute": true,
      "interface": "en0",
      "inBps": 1500000,
      "outBps": 250000
    },
    "processes": {
      "topMemory": [
        {
          "pid": 1,
          "ppid": 0,
          "pgid": 1,
          "ageS": 5,
          "cpuS": 1,
          "pcpu": 2,
          "rssMB": 300,
          "name": "Google Chrome Helper (Renderer) with a long name",
          "cpu": 2
        }
      ],
      "topCpu": [
        {
          "pid": 2,
          "ppid": 1,
          "pgid": 2,
          "ageS": 5,
          "cpuS": 1,
          "pcpu": 50.5,
          "rssMB": 30,
          "name": "node",
          "cpu": 50.5
        }
      ],
      "heavy": {
        "node": 1,
        "cargo": 0,
        "postgres": 0,
        "chrome": 1,
        "vm": 0
      }
    },
    "leftovers": {
      "summary": "1 spinning (1.0 cores), 0 waiting loops, oldest 20m00s",
      "spinningCount": 1,
      "cores": 1,
      "loopCount": 0,
      "oldestS": 1200,
      "longLived": []
    }
  },
  "verdict": "stop",
  "reasons": [
    "battery 15% and discharging",
    "memory 20% free",
    "memory pressure warning",
    "swap 5001 MB used",
    "disk 11.7 GB free",
    "load 12.1 on 8 cores",
    "CPU speed limited to 80%",
    "note: 1 process spinning for over 10 min (headroom procs)"
  ],
  "errors": {
    "gpu": "no GPU"
  },
  "headroom": {
    "running": 0,
    "waiting": 0
  }
}
"""#

  static let NODE_USAGE = #"""
usage: node headroom.mjs <command>
  status [--json]   what the Mac has left, one line per resource, Headroom's queue, then the verdict
  check             one line: go, light or stop with reasons; exits 0, 10 or 20
  run [--type T] [--label TEXT] [--priority N] [--max-wait SECONDS] [--force] [--session ID] [--env NAME] [--keep-tmp] [--no-own-tmp] [--quiet] -- <command> [args...]
                    wait for a turn, run the command, report what it used and left behind on stderr; exits with the command's code, 75 if --max-wait ran out
  board [--json]    who runs what, who waits and why
  room [--json]     how many more of each type fit right now
  ledger [--json] [--type T]
                    finished runs per type: durations, memory, disk, left behind, estimate basis
  last [N] [--session ID] [--type T] [--json]
                    the last N finished runs (default 5) with every recorded number
  plan [--json] -- <command>
                    type, estimate, whether it would start now and its expected effect; runs nothing
  residue [--json] [--clean-headroom-tmp]
                    files left behind: Headroom's kept temp folders, leftovers per type, old entries in the temp folder
  shadow [--json]   what looser memory rules would have started earlier, and what happened
  procs [--json]    processes hanging around outside Headroom: spinning, forgotten wait loops, long-lived; stops nothing
  note "<text>" [--all] [--for HOURS] [--session ID]
                    warn the other agents: a note for this project (--all: the whole Mac), 4 hours unless --for (at most 72)
  note --done <id>  remove a note (anyone may)
  notes [--json] [--everything]
                    active notes for this project and the whole Mac (--everything: all projects), newest first
  view [--port N] [--stay]
                    a live page on 127.0.0.1 (port 4700): the Mac's resources, Headroom's jobs, what eats the most; read-only, stops after 15 min unused
  hook              PreToolUse hook: reads the agent's JSON on stdin, denies heavy commands with a headroom run line
  install --print [claude|codex] [--into FILE [--remove]]
                    print the hook settings for Claude Code and Codex; with an agent, its JSON only;
                    --into: FILE with Headroom's hooks merged in (--remove: taken out); writes nothing
"""#

  static var binary: String { builtBinary }

  struct Out { var code: Int32; var stdout: String; var stderr: String }

  static func headroom(_ args: [String], env extra: [String: String] = [:]) throws -> Out {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: binary)
    p.arguments = args
    var env = ProcessInfo.processInfo.environment
    for (k, v) in extra { env[k] = v }
    p.environment = env
    let o = Pipe(), e = Pipe()
    p.standardOutput = o
    p.standardError = e
    try p.run()
    let out = o.fileHandleForReading.readDataToEndOfFile(), err = e.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return Out(code: p.terminationStatus, stdout: String(decoding: out, as: UTF8.self), stderr: String(decoding: err, as: UTF8.self))
  }

  static func fakeEnv() throws -> (dir: String, env: [String: String]) {
    let dir = NSTemporaryDirectory() + "headroom-cli-" + UUID().uuidString
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let fake = dir + "/fake.json"
    try Data(FAKE.utf8).write(to: URL(fileURLWithPath: fake))
    return (dir, ["HEADROOM_STATE": dir + "/state", "HEADROOM_CONFIG": dir + "/none.json", "HEADROOM_FAKE_READING": fake])
  }

  @Test("status, status --json and check print what Node prints") func statusLikeNode() throws {
    let (dir, env) = try Self.fakeEnv()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let s = try Self.headroom(["status"], env: env)
    #expect(s.code == 0)
    #expect(s.stdout == Self.NODE_STATUS + "\n")
    let j = try Self.headroom(["status", "--json"], env: env)
    #expect(j.stdout.split(separator: "\n", omittingEmptySubsequences: false).filter { !$0.contains("\"at\":") }.joined(separator: "\n") == Self.NODE_STATUS_JSON + "\n")
    let c = try Self.headroom(["check"], env: env)
    #expect(c.code == 20)
    #expect(c.stdout == Self.NODE_STATUS.split(separator: "\n").last!.dropFirst(10) + "\n")
    #expect(FileManager.default.fileExists(atPath: dir + "/state/headroom.db"))
    #expect(FileManager.default.fileExists(atPath: dir + "/state/last.txt"))
  }

  @Test("unknown command prints usage and exits 2; help exits 0") func usage() throws {
    let u = try Self.headroom(["bogus"], env: ["HEADROOM_CONFIG": "/nonexistent.json"])
    #expect(u.code == 2)
    let native = Self.NODE_USAGE
      .replacingOccurrences(of: "usage: node headroom.mjs <command>", with: "usage: headroom <command>")
      .replacingOccurrences(of: "  install --print [claude|codex]", with: """
        install [--claude] [--codex] [--dry-run]
                          add Headroom's hooks to ~/.claude/settings.json and ~/.codex/hooks.json: backup, diff, then write
        uninstall [--claude] [--codex] [--dry-run]
                          take Headroom's hooks out of the same files
        uninstall --all [--purge] [--yes] [--dry-run] [--force]
                          remove Headroom: wait for running jobs, then hooks, plugin, app, command; history stays unless --purge
        install --print [claude|codex]
      """)
    #expect(u.stdout == native + "\n")
    #expect(try Self.headroom(["--help"], env: ["HEADROOM_CONFIG": "/nonexistent.json"]).code == 0)
  }
}

extension HeadroomTests {
  static let SEED = #"""
INSERT INTO ledger (type, label, project, session, cmd, forced, status, exit_code, waited_s, duration_s, peak_mb, cpu_s, cores_used, load_start, load_avg, disk_peak_mb, swap_grew_mb, tmp_left_mb, tmp_files, tmp_state, cwd_grew_mb, est_minutes, est_mem_mb, est_basis, quiet_max_s, started_at, ended_at) VALUES
 ('test-suite', 'unit tests', 'proj', '92272bf7-aaaa', 'npm test', 0, 'done', 0, 3.2, 95.5, 812.4, 210.2, 2.2, 0.4, 0.6, 120, 0, 0, 0, 'removed', 1.5, 2, 900, 'guess', 40, '2026-12-01T10:00:00.000Z', '2026-12-01T10:01:35.500Z'),
 ('test-suite', NULL, 'proj', NULL, 'npm test', 1, 'done', 1, 0, 30, 400, 50, NULL, NULL, NULL, 80, 12, 3.4, 2, 'kept 24h', 0, 1.6, 812, '1 run, 1m36s', NULL, '2026-12-02T10:00:00.000Z', '2026-12-02T10:00:30.000Z'),
 ('build', 'release build', 'proj', 'de9ac7cf-bbbb', 'cargo build --release', 0, 'done', 0, 120, 600, 3000, 2400, 4, 1.2, 1.5, 2048, 512, 0, 0, 'removed', 300, 10, 2500, 'guess', 300, '2026-12-03T10:00:00.000Z', '2026-12-03T10:10:00.000Z'),
 ('build', NULL, 'other', NULL, 'cargo build', 0, 'lost', NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '2026-12-04T10:00:00.000Z', '2026-12-04T10:05:00.000Z'),
 ('other', NULL, 'proj', NULL, 'make', 0, 'done', 0, 0, 2, 20, 1, 0.5, 0.2, 0.2, 0, 0, 0, 0, 'removed', 0, 2, 500, 'guess', NULL, '2026-12-05T10:00:00.000Z', '2026-12-05T10:00:02.000Z');
"""#

  static let SEED_FAKE = #"""
{"readings":{"memory":{"totalBytes":8589934592,"freePercent":60,"availableMB":4915,"pressureLevel":1,"swapUsedMB":100,"swapTotalMB":1024},"cpu":{"cores":8,"performanceCores":4,"efficiencyCores":4,"load":[2,2,2],"perCore":0.25},"disk":{"freeBytes":50000000000,"totalBytes":245000000000,"freeGB":50,"usedPercent":80},"battery":{"present":false,"source":"AC Power"},"thermal":{"speedLimit":null},"network":{"defaultRoute":true,"interface":"en0"},"processes":{"topMemory":[],"topCpu":[],"heavy":{}}}}
"""#

  static let NODE_LEDGER = #"""
type           project runs failed lost  median   range              memory  disk peak  left  basis
build          other      1      0    1 unknown -                  unknown    unknown      - unknown type
build          proj       1      0    0  10m00s 10m00s to 10m00s   unknown    unknown 300 MB unknown type
other          proj       1      0    0      2s 2s to 2s             20 MB       0 MB   0 MB 1 run
test-suite     proj       2      1    0   1m36s 1m36s to 1m36s      812 MB     120 MB   2 MB 1 run
"""#

  static let NODE_LAST = #"""
#5 other  proj  -  ended 2026-12-05 10:00Z  done exit 0
  took 2s, waited 0s, peak 20 MB, 0.5 cores, 1 CPU s; Mac load 0.2x per core at start, 0.2x average; estimate was 2m00s, 500 MB (guess)
  disk peak 0 MB (whole Mac), swap grew 0 MB over the run, left nothing in temp (removed), folder grew 0 MB
#4 build  other  -  ended 2026-12-04 10:05Z  lost
  took unknown, waited 0s, peak unknown, ? cores, ? CPU s; load not recorded
  disk and leftovers not recorded (older run)
#3 release build  build  proj  de9ac7cf  ended 2026-12-03 10:10Z  done exit 0
  took 10m00s, waited 2m00s, peak 3.0 GB, 4 cores, 2400 CPU s, longest quiet 5m; Mac load 1.2x per core at start, 1.5x average; estimate was 10m00s, 2.5 GB (guess)
  disk peak 2.0 GB (whole Mac), swap grew 512 MB over the run, left nothing in temp (removed), folder grew 300 MB
"""#

  static let NODE_ROOM = #"""
test-file      8 more  (about 1m00s, 400 MB, 1 cores, 100 MB disk; estimate: guess)
test-suite     4 more  (heavy, about 1m35s, 812 MB, 2.2 cores, 120 MB disk; estimate: 1 run)
rust-build     1 more  (heavy, about 8m00s, 2.5 GB, 6 cores, 3.0 GB disk; estimate: guess)
js-build       2 more  (heavy, about 10m00s, 1.5 GB, 4 cores, 400 MB disk; estimate: guess)
jvm-build      1 more  (heavy, about 8m00s, 2.5 GB, 6 cores, 3.0 GB disk; estimate: guess)
image-build    1 more  (heavy, about 8m00s, 2.5 GB, 6 cores, 3.0 GB disk; estimate: guess)
browser-sweep  2 more  (heavy, about 10m00s, 1.5 GB, 4 cores, 200 MB disk; estimate: guess)
bench          1 more  (heavy, about 15m00s, 2.5 GB, 4 cores, 5.0 GB disk; estimate: guess)
xcode          1 more  (heavy, about 10m00s, 3.0 GB, 6 cores, 3.0 GB disk; estimate: guess)
install        5 more  (about 2m00s, 600 MB, 2 cores, 500 MB disk; estimate: guess)
other          20+ more  (about 2s, 20 MB, 1 cores, 0 MB disk; estimate: 1 run)
memory    room 3.5 GB: 4.9 GB available − floor 1.4 GB (17% of memory, no swap onset yet) − Headroom jobs 0 MB
project   proj (estimates from its own runs, else the guess)
now       0 running, 0 waiting
verdict   go
"""#

  static func headroom(_ args: [String], env extra: [String: String], cwd: String) throws -> Out {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: binary)
    p.arguments = args
    var env = ProcessInfo.processInfo.environment
    for (k, v) in extra { env[k] = v }
    p.environment = env
    p.currentDirectoryURL = URL(fileURLWithPath: cwd)
    let o = Pipe(), e = Pipe()
    p.standardOutput = o
    p.standardError = e
    try p.run()
    let out = o.fileHandleForReading.readDataToEndOfFile(), err = e.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return Out(code: p.terminationStatus, stdout: String(decoding: out, as: UTF8.self), stderr: String(decoding: err, as: UTF8.self))
  }

  static func seeded() throws -> (dir: String, work: String, env: [String: String]) {
    let dir = NSTemporaryDirectory() + "headroom-seed-" + UUID().uuidString
    let work = dir + "/proj"
    try FileManager.default.createDirectory(atPath: work, withIntermediateDirectories: true)
    try Data(SEED_FAKE.utf8).write(to: URL(fileURLWithPath: dir + "/fake.json"))
    let env = [
      "HEADROOM_STATE": dir + "/state", "HEADROOM_CONFIG": dir + "/none.json", "HEADROOM_FAKE_READING": dir + "/fake.json", "HEADROOM_TMP_ROOT": dir + "/gtmp",
      "HEADROOM_CLAUDE_PROJECTS": dir + "/projects",
    ]
    let db = try Store.open(dir + "/state")
    try db.exec(SEED)
    db.close()
    return (dir, work, env)
  }

  @Test("install --print writes nothing and prints both settings") func installPrint() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
    let r = try Self.headroom(["install", "--print"])
    #expect(r.code == 0)
    #expect(r.stdout.contains("\"matcher\": \"Bash\""))
    #expect(r.stdout.contains("\"matcher\": \"^Bash$\""))
    #expect(r.stdout.contains("sh \\\"\(root)/hooks/pretool.sh\\\""))
    let home = NSTemporaryDirectory() + "headroom-nohome-" + UUID().uuidString
    try mkdirp(home)
    defer { try? FileManager.default.removeItem(atPath: home) }
    let none = try Self.headroom(["install"], env: ["HOME": home])
    #expect(none.code == 2 && none.stderr.contains("no Claude Code (~/.claude) or Codex (~/.codex) found"))
    #expect(try FileManager.default.contentsOfDirectory(atPath: home) == [])
  }

  @Test("board marks quiet and overdue jobs and lists processes left behind") func boardOverdue() throws {
    let (dir, work, env) = try Self.seeded()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let pid = Double(ProcessInfo.processInfo.processIdentifier)
    let now = nowMs()
    let db = try Store.open(dir + "/state")
    try db.exec("DELETE FROM ledger")
    try db.prepare("INSERT INTO jobs (state, type, heavy, project, pid, arrived_at, started_at, heartbeat, quiet_s) VALUES ('running', 'test-suite', 1, ?, ?, ?, ?, ?, 180)")
      .run("proj", .number(pid), .number(now - 7200e3), .number(now - 7200e3), .number(now))
    try db.prepare("INSERT INTO ledger (type, status, exit_code, ended_at, left_alive, left_procs) VALUES ('xcode', 'done', 0, ?, 1, ?)")
      .run(.string(isoString(now)), .string(([["pid": .number(pid), "name": "node"]] as JSON).stringify()))
    db.close()
    let b = try JSON.parse(try Self.headroom(["board", "--json"], env: env, cwd: work).stdout)
    #expect(b["running"][0]["quietSeconds"] == 180)
    #expect(b["running"][0]["overdue"] == true)
    #expect(b["leftBehind"][0]["procs"][0]["pid"] == .number(pid))
    let text = try Self.headroom(["board"], env: env, cwd: work).stdout
    #expect(b["running"][0]["standing"] == "stalled" && b["running"][0]["counted"] == false && b["running"][0]["remainingS"].isNull)
    #expect(text.contains("test-suite  proj  -  2h00m elapsed, stalled 3m, slot freed\n"), "\(text)")
    #expect(re("left +behind by #\\d+ xcode .*still running: node \\(pid \(Int(pid))\\)").test(text), "\(text)")
  }

  @Test("ledger, last and room print what Node prints on the same database") func readOnlyLikeNode() throws {
    let (dir, work, env) = try Self.seeded()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    #expect(try Self.headroom(["ledger"], env: env, cwd: work).stdout == Self.NODE_LEDGER + "\n")
    #expect(try Self.headroom(["last", "3"], env: env, cwd: work).stdout == Self.NODE_LAST + "\n")
    #expect(try Self.headroom(["room"], env: env, cwd: work).stdout == Self.NODE_ROOM + "\n")
  }
}

extension HeadroomTests {
  static let HEALTHY = #"""
{"readings":{"memory":{"totalBytes":8589934592,"freePercent":60,"availableMB":4915,"pressureLevel":1,"swapUsedMB":100,"swapTotalMB":1024},"cpu":{"cores":8,"performanceCores":4,"efficiencyCores":4,"load":[2,2,2],"perCore":0.25},"disk":{"freeBytes":50000000000,"totalBytes":245000000000,"freeGB":50,"usedPercent":80},"battery":{"present":false,"source":"AC Power"},"thermal":{"speedLimit":null},"network":{"defaultRoute":true,"interface":"en0"},"processes":{"topMemory":[],"topCpu":[],"heavy":{}}}}
"""#

  struct RunEnv {
    var dir: String
    var env: [String: String]
    var state: String { env["HEADROOM_STATE"]! }
    func ledger() throws -> [JSON] {
      let db = try Store.open(state)
      defer { db.close() }
      return try db.prepare("SELECT * FROM ledger ORDER BY id").all()
    }
    func run(_ args: [String], _ extra: [String: String] = [:], cwd: String? = nil, input: String? = nil) throws -> Out {
      try HeadroomTests.exec(args, env.merging(extra) { $1 }, cwd ?? dir, input)
    }
    func start(_ args: [String]) throws -> Started { try Started(args, env, dir) }
  }

  static func runEnv() throws -> RunEnv {
    let dir = NSTemporaryDirectory() + "headroom-run-" + UUID().uuidString
    try FileManager.default.createDirectory(atPath: dir + "/vm", withIntermediateDirectories: true)
    try Data(HEALTHY.utf8).write(to: URL(fileURLWithPath: dir + "/fake.json"))
    return RunEnv(dir: dir, env: [
      "HEADROOM_CLAUDE_PROJECTS": dir + "/projects", "HEADROOM_STATE": dir + "/state", "HEADROOM_TMP_ROOT": dir + "/gtmp", "HEADROOM_QUIET": "",
      "HEADROOM_FAKE_READING": dir + "/fake.json", "HEADROOM_POLL_SECONDS": "0.3", "HEADROOM_VM_DIR": dir + "/vm", "HEADROOM_CONFIG": dir + "/none.json",
      "HEADROOM_NODE": "", "HEADROOM_TELL": "", "CLAUDE_CODE_SESSION_ID": "",
    ])
  }

  static func exec(_ args: [String], _ env: [String: String], _ cwd: String, _ input: String? = nil, exe: String? = nil) throws -> Out {
    let io = NSTemporaryDirectory() + "headroom-io-" + UUID().uuidString
    try FileManager.default.createDirectory(atPath: io, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: io) }
    FileManager.default.createFile(atPath: io + "/in", contents: Data((input ?? "").utf8))
    FileManager.default.createFile(atPath: io + "/out", contents: nil)
    FileManager.default.createFile(atPath: io + "/err", contents: nil)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe ?? binary)
    p.arguments = args
    p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }
    p.currentDirectoryURL = URL(fileURLWithPath: cwd)
    p.standardInput = FileHandle(forReadingAtPath: io + "/in")
    p.standardOutput = FileHandle(forWritingAtPath: io + "/out")
    p.standardError = FileHandle(forWritingAtPath: io + "/err")
    try p.run()
    bound(p)
    p.waitUntilExit()
    return Out(code: p.terminationStatus, stdout: readText(io + "/out") ?? "", stderr: readText(io + "/err") ?? "")
  }

  final class Started {
    let p = Process()
    let err: String
    init(_ args: [String], _ env: [String: String], _ cwd: String) throws {
      err = NSTemporaryDirectory() + "headroom-err-" + UUID().uuidString
      FileManager.default.createFile(atPath: err, contents: nil)
      p.executableURL = URL(fileURLWithPath: HeadroomTests.binary)
      p.arguments = args
      p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }
      p.currentDirectoryURL = URL(fileURLWithPath: cwd)
      p.standardInput = FileHandle.nullDevice
      p.standardOutput = FileHandle.nullDevice
      p.standardError = FileHandle(forWritingAtPath: err)
      try p.run()
    }
    func finish() -> String {
      p.waitUntilExit()
      defer { try? FileManager.default.removeItem(atPath: err) }
      return readText(err) ?? ""
    }
  }

  static func hookInput(_ command: String, _ cwd: String = "/tmp", description: String? = nil, session: String = "abc-123") -> String {
    var t: JSON = ["command": .string(command)]
    if let description { t["description"] = .string(description) }
    return (["tool_name": "Bash", "session_id": .string(session), "cwd": .string(cwd), "tool_input": t] as JSON).stringify()
  }

  @Test("ps time and process tree") func psTree() {
    #expect(Run.parseTime("0:01.50") == 1.5)
    #expect(Run.parseTime("12:34.56") == 754.56)
    #expect(Run.parseTime("1:02:03") == 3723)
    #expect(Run.parseTime("2-00:00:01") == 172801)
    let ps = """
  PID  PPID  PGID    RSS      TIME
    1     0     1   4096   9:00.00
  100     1   100  10240   0:02.00
  101   100   100  20480   0:01.00
  102   101   100  10240   0:00.50
  103   101   100   2048   0:00.25
  200     1   200  99999   5:00.00
  300     1   100  99999   5:00.00

"""
    let seen = Run.PidMap<Double>(), members = Run.Members()
    #expect(Run.treeUsage(ps, 100, seen, members) == ["rssMB": 42, "cpuS": 3.75])
    let later = ps.replacingOccurrences(of: "  102   101   100  10240   0:00.50\n", with: "").replacingOccurrences(of: "  103   101", with: "  103     1")
    #expect(Run.treeUsage(later, 100, seen, members) == ["rssMB": 32, "cpuS": 3.75])
    #expect(members.keys.sorted() == [100, 101, 103])
    let t = """
  PID  PPID  PGID    RSS      TIME  ELAPSED COMM
  100     1   100  10240   0:02.00    00:10 node
  101   100   100  10240   0:02.00    00:08 sh

"""
    let m = Run.Members()
    _ = Run.treeUsage(t, 100, Run.PidMap(), m, 1_000_000)
    #expect(m.keys == [100, 101])
    #expect(m.map[100]! == 990_000 && m.map[101]! == 992_000)
    let reused = """
  PID  PPID  PGID    RSS      TIME  ELAPSED COMM
  101     1   555  10240   0:02.00    00:01 other

"""
    #expect(Run.treeUsage(reused, nil, Run.PidMap(), m, 1_004_000) == ["rssMB": 0, "cpuS": 0])
    #expect(m.map.count == 0)
    #expect(Format.span(72) == "1m12s")
    #expect(Format.span(3) == "3s")
  }

  @Test("run records a ledger row") func runRecords() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    let r = try r0.run(["run", "--label", "nap", "--", "sleep", "1.5"])
    #expect(r.code == 0, "\(r.stderr)")
    #expect(re("^headroom: other took \\ds \\(command 1; no earlier successful run to compare with(; Mac [\\d.]+x overbooked)?\\), peak \\d+ MB, [\\d.]+ cores, waited \\ds\\nheadroom: disk peak \\d+ MB \\(whole Mac\\), left nothing in temp \\(removed\\), folder (grew|shrank) [\\d.]+ (MB|GB)\\n(headroom: attention: [^\\n]+\\n)?$").test(r.stderr), "\(r.stderr)")
    let row = try r0.ledger().last!
    #expect(row["tmp_state"] == "removed")
    #expect(row["swap_grew_mb"] == 0)
    #expect(row["left_alive"] == 0)
    #expect(row["load_start"].jsNum >= 0 && row["load_avg"].jsNum >= 0 && row["cores_used"].jsNum >= 0)
    #expect(row["est_basis"].jsText.hasPrefix("this exact command has not finished"))
    #expect(row["cmd_key"].jsText.count == 24)
    #expect(row["type"] == "other")
    #expect(row["label"] == "nap")
    #expect(row["status"] == "done")
    #expect(row["exit_code"] == 0)
    #expect(row["duration_s"].jsNum >= 1)
    #expect(row["cmd"] == "sleep 1.5")
    #expect(row["project"] == .string(basename(r0.dir)))
    #expect(re("^\\d{4}-\\d\\d-\\d\\dT\\S+Z go\\n$").test(readText(r0.state + "/last.txt") ?? ""))
  }

  @Test("run passes a failure through and records it") func runFailure() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    #expect(try r0.run(["run", "--", "false"]).code == 1)
    #expect(try r0.ledger().last!["exit_code"] == 1)
  }

  @Test("two heavy jobs that fit run side by side when the config lifts the cap") func twoHeavy() throws {
    var r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    try Data(#"{"queue":{"maxHeavy":null,"maxLight":null}}"#.utf8).write(to: URL(fileURLWithPath: r0.dir + "/open.json"))
    r0.env["HEADROOM_CONFIG"] = r0.dir + "/open.json"
    try Store.open(r0.state).close()
    let a = try r0.start(["run", "--type", "test-suite", "--", "sleep", "2"])
    let b = try r0.start(["run", "--type", "test-suite", "--", "sleep", "2"])
    let err = a.finish() + b.finish()
    #expect(a.p.terminationStatus == 0 && b.p.terminationStatus == 0, "\(err)")
    #expect(!err.contains("headroom: waiting"), "\(err)")
    let rows = try r0.ledger().filter { $0["type"] == "test-suite" }
    #expect(rows.count == 2)
    if rows.count == 2 {
      let x = rows[0], y = rows[1]
      #expect(parseISO(y["started_at"].jsText)! < parseISO(x["started_at"].jsText)! + x["duration_s"].jsNum * 1000)
      #expect(x["waited_s"].jsNum < 1 && y["waited_s"].jsNum < 1)
    }
  }

  @Test("a waiting run starts as soon as the run before it ends, not at the next poll") func wakeOnEnd() throws {
    var r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    try Data(#"{"queue":{"maxHeavy":1}}"#.utf8).write(to: URL(fileURLWithPath: r0.dir + "/one.json"))
    r0.env["HEADROOM_CONFIG"] = r0.dir + "/one.json"
    r0.env["HEADROOM_POLL_SECONDS"] = "30"
    let db = try Store.open(r0.state)
    defer { db.close() }
    let a = try r0.start(["run", "--type", "test-suite", "--", "sleep", "1"])
    let until = nowMs() + 10_000
    while try db.prepare("SELECT COUNT(*) AS n FROM jobs WHERE state = 'running'").get()!["n"] == 0 && nowMs() < until { usleep(20_000) }
    let b = try r0.start(["run", "--type", "test-suite", "--", "true"])
    let t0 = nowMs()
    let err = a.finish() + b.finish()
    #expect(a.p.terminationStatus == 0 && b.p.terminationStatus == 0, "\(err)")
    #expect(err.contains("1 heavy job running, at most 1"), "\(err)")
    #expect(nowMs() - t0 < 10_000)
    let rows = try r0.ledger().filter { $0["type"] == "test-suite" }
    #expect(rows.count == 2)
    if rows.count == 2 {
      let x = rows[0], y = rows[1]
      let gap = parseISO(y["started_at"].jsText)! - (parseISO(x["started_at"].jsText)! + x["duration_s"].jsNum * 1000)
      #expect(gap >= 0 && gap < 1000, "\(gap) ms")
    }
  }

  @Test("a2: a ghost row whose pid now belongs to another process is lost; a live job that stops beating frees its slot") func ghostRow() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    let other = Process()
    other.executableURL = URL(fileURLWithPath: "/bin/sleep")
    other.arguments = ["30"]
    try other.run()
    defer { other.terminate(); other.waitUntilExit() }
    let pid = Double(other.processIdentifier), start = Native.startTime(other.processIdentifier)!
    let now = nowMs()
    let ins = "INSERT INTO jobs (state, type, heavy, label, project, session, pid, pid_start, arrived_at, started_at, heartbeat, beat_every) VALUES ('running', 'test-suite', 1, 'ghost', 'Headroom', 's-ghost', ?, ?, ?, ?, ?, 2000)"
    let db = try Store.open(r0.state)
    try db.prepare(ins).run(.number(pid), .number(start - 60000), .number(now - 1_200_000), .number(now - 1_200_000), .number(now - 600_000))
    db.close()
    let t0 = nowMs()
    let r = try r0.run(["run", "--type", "bench", "--max-wait", "20", "--", "true"])
    #expect(r.code == 0, "\(r.stderr)")
    #expect(nowMs() - t0 < 5000)
    #expect(try r0.ledger().map { [$0["type"], $0["status"]] } == [["test-suite", "lost"], ["bench", "done"]])
    let db2 = try Store.open(r0.state)
    try db2.prepare(ins).run(.number(pid), .number(start), .number(now - 1_200_000), .number(now - 1_200_000), .number(now - 60_000))
    db2.close()
    let r2 = try r0.run(["run", "--type", "bench", "--max-wait", "20", "--", "true"])
    #expect(r2.code == 0, "\(r2.stderr)")
    let board = try JSON.parse(try r0.run(["board", "--json"]).stdout)
    #expect(board["running"].array.map { [$0["label"], $0["standing"], $0["counted"]] } == [["ghost", "stopped", false]])
    #expect(re("ghost.* no heartbeat for 1m\\d\\ds, slot freed").test(try r0.run(["board"]).stdout))
  }

  @Test("a stopped headroom run (SIGSTOP) frees its slot once its heartbeat is stale, and counts again when it resumes") func stoppedRun() throws {
    var r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    try Data(#"{"queue":{"sampleSeconds":0.2}}"#.utf8).write(to: URL(fileURLWithPath: r0.dir + "/fast.json"))
    r0.env["HEADROOM_CONFIG"] = r0.dir + "/fast.json"
    let a = try r0.start(["run", "--type", "test-suite", "--label", "held", "--", "sleep", "16"])
    let db = try Store.open(r0.state)
    defer { db.close() }
    let until = nowMs() + 10_000
    while try db.prepare("SELECT COUNT(*) AS n FROM jobs WHERE state = 'running' AND foot_mb IS NOT NULL").get()!["n"] == 0 && nowMs() < until { usleep(20_000) }
    kill(a.p.processIdentifier, SIGSTOP)
    let t0 = nowMs()
    let r = try r0.run(["run", "--type", "bench", "--max-wait", "30", "--", "true"])
    let waited = nowMs() - t0
    kill(a.p.processIdentifier, SIGCONT)
    #expect(r.code == 0, "\(r.stderr)")
    #expect(waited > 9000 && waited < 16000, "\(waited) ms")
    #expect(r.stderr.contains("a bench runs alone"), "\(r.stderr)")
    usleep(1_000_000)
    let b = try r0.run(["run", "--type", "bench", "--max-wait", "1", "--", "true"])
    #expect(b.code == 75, "\(b.stderr)")
    let err = a.finish()
    #expect(a.p.terminationStatus == 0, "\(err)")
    let rows = try r0.ledger()
    #expect(rows.map { [$0["label"], $0["status"]] } == [[.null, "done"], ["held", "done"]])
    #expect(rows.last!["mem_basis"] == "footprint")
  }

  @Test("max wait gives up with 75 and runs nothing") func maxWait() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    let db = try Store.open(r0.state)
    let now = nowMs()
    try db.prepare("INSERT INTO jobs (state, type, heavy, project, session, pid, arrived_at, started_at, heartbeat) VALUES ('running', 'rust-build', 1, 'Other', 'abcdef123456', ?, ?, ?, ?)")
      .run(.number(Double(getpid())), .number(now), .number(now), .number(now))
    db.close()
    defer {
      if let db3 = try? Store.open(r0.state) {
        try? db3.exec("DELETE FROM jobs")
        db3.close()
      }
    }
    let r = try r0.run(["run", "--type", "bench", "--max-wait", "1", "--", "touch", r0.dir + "/ran"])
    #expect(r.code == 75)
    #expect(re("gave up after 1s \\(--max-wait 1\\) without running the command, behind other Headroom jobs: running rust-build in Other \\(session abcdef12, about \\S+ left\\): 1 heavy job running, a bench runs alone; exit 75").test(r.stderr), "\(r.stderr)")
    #expect(!FileManager.default.fileExists(atPath: r0.dir + "/ran"))
    let plan = try JSON.parse(try r0.run(["plan", "--json", "--", "cargo", "build"]).stdout)
    #expect(plan["type"] == "rust-build")
    #expect(plan["admitNow"] == false)
    let db2 = try Store.open(r0.state)
    #expect(try db2.prepare("SELECT COUNT(*) AS n FROM jobs WHERE state = 'waiting'").get()!["n"] == 0)
    db2.close()
  }

  @Test("hook denies a heavy command with a headroom run line") func hookDenies() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    let db = try Store.open(r0.state)
    let known = Hook.key(Hook.dirOf(r0.dir), "npm test")
    for d in [2.0, 2.2] { try Store.record(db, ["type": "test-suite", "project": .string(basename(r0.dir)), "cmd_key": JSON(known)], ["status": "done", "durationS": .number(d), "peakMB": 50, "cpuS": 1, "exitCode": 0, "loadAvg": 0.5]) }
    db.close()
    let r = try r0.run(["hook"], input: Self.hookInput("cd . && npm test 2>&1 | tail -5", r0.dir))
    #expect(r.code == 0)
    let out = try JSON.parse(r.stdout)["hookSpecificOutput"]
    #expect(out["hookEventName"] == "PreToolUse")
    #expect(out["permissionDecision"] == "deny")
    let reason = out["permissionDecisionReason"].jsText
    #expect(reason.contains("as shown): cd . && \"\(Self.binary)\" run --session abc-123 -- npm test 2>&1 | tail -5"), "\(reason)")
    #expect(!reason.contains("node "))
    #expect(re("heavy test-suite").test(reason))
    #expect(re("\\(about \\d+s[^;]* and \\d+ MB; estimate: 2 runs of this exact command, \\d+s to \\d+s.*\\)").test(reason), "\(reason)")
    let elsewhere = try JSON.parse(try r0.run(["hook"], input: Self.hookInput("cd code && npm test", r0.dir)).stdout)["hookSpecificOutput"]["permissionDecisionReason"].jsText
    #expect(elsewhere.contains("duration unknown (no successful run of this exact command here yet)"), "\(elsewhere)")
    #expect(reason.components(separatedBy: "\n").last == "You decide: add --force after \"run\" to start now regardless (not possible while the Mac says stop).")
    #expect(reason.contains("Headroom never stops or kills your commands; if your own command timeout hits, the run is stopped with it and recorded (headroom last)."))
    #expect(reason.components(separatedBy: "\n").count <= 7)
  }

  @Test("hook is silent for light commands, unknown commands and garbage") func hookSilent() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    for input in [Self.hookInput("node --test test/a.test.js"), Self.hookInput("ls -la"), "not json at all", "", "{\"tool_input\":{}}", "[]"] {
      let r = try r0.run(["hook"], input: input)
      #expect(r.code == 0, "\(input)")
      #expect(r.stdout == "", "\(input)")
    }
  }

  @Test("task names: a deny remembers the description and the next headroom run uses it as its label") func taskNames() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    let config = r0.dir + "/nap.json"
    try Data(#"{"types":{"nap":{"heavy":true,"match":["^sleep(?=\\s|$)"]}}}"#.utf8).write(to: URL(fileURLWithPath: config))
    func hook(_ input: String) throws -> Out { try r0.run(["hook"], ["HEADROOM_CONFIG": config], input: input) }
    let name = "Run the paced upload ladder (1, 5, 20 people)"
    let out = try JSON.parse(try hook(Self.hookInput("sleep 0.2 2>&1 | tail -1", r0.dir, description: name, session: "sess-1")).stdout)["hookSpecificOutput"]
    #expect(out["permissionDecision"] == "deny")
    #expect(out["permissionDecisionReason"].jsText.contains("run --session sess-1 -- sleep 0.2 2>&1 | tail -1"))
    func label() throws -> JSON { try r0.ledger().last!["label"] }
    #expect(try r0.run(["run", "--quiet", "--session", "sess-1", "--", "sleep", "0.2"]).code == 0)
    #expect(try label() == .string(name))
    #expect(try r0.run(["run", "--quiet", "--session", "sess-1", "--label", "mine", "--", "sleep", "0.2"]).code == 0)
    #expect(try label() == "mine")
    #expect(try r0.run(["run", "--quiet", "--session", "sess-other", "--", "sleep", "0.2"]).code == 0)
    #expect(try label() == .null)
    let db = try Store.open(r0.state)
    try db.exec("UPDATE hints SET at = at - 31 * 60000")
    db.close()
    #expect(try r0.run(["run", "--quiet", "--session", "sess-1", "--", "sleep", "0.2"]).code == 0)
    #expect(try label() == .null)
    #expect(try hook(Self.hookInput("cd . && node \"/x/headroom.mjs\" run --quiet -- sleep 0.3 > /dev/null", r0.dir, description: "Newer\nname", session: "sess-2")).stdout == "")
    #expect(try hook(Self.hookInput("node \"/x/headroom.mjs\" run --label x -- sleep 0.4", r0.dir, description: "Ignored", session: "sess-2")).stdout == "")
    #expect(try r0.run(["run", "--quiet", "--session", "sess-2", "--", "sleep", "0.3"]).code == 0)
    #expect(try label() == "Newer name")
    #expect(try hook(Self.hookInput("cd . && \"/x/bin/headroom\" run --quiet -- sleep 0.35", r0.dir, description: "Native name", session: "sess-3")).stdout == "")
    #expect(try r0.run(["run", "--quiet", "--session", "sess-3", "--", "sleep", "0.35"]).code == 0)
    #expect(try label() == "Native name")
    let db2 = try Store.open(r0.state)
    #expect(try db2.prepare("SELECT COUNT(*) AS n FROM hints WHERE description = 'Ignored'").get()!["n"] == 0)
    db2.close()
  }

  @Test("pretool.sh hands the hook to the native binary and falls back to Node") func pretoolNative() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
    func sh(_ input: String, _ extra: [String: String]) throws -> Out {
      var env = r0.env.merging(extra) { $1 }
      env.removeValue(forKey: "HEADROOM_NODE")
      var full = ProcessInfo.processInfo.environment.merging(env) { $1 }
      full.removeValue(forKey: "HEADROOM_NODE")
      return try Self.exec([root + "/hooks/pretool.sh"], full, r0.dir, input, exe: "/bin/sh")
    }
    let native = ["HEADROOM_BIN": Self.binary]
    for c in ["ls -la", "git status", "node headroom.mjs run -- npm test", "headroom run -- npm test", "\"/x/bin/headroom\" run -- cargo build"] {
      let r = try sh(Self.hookInput(c), native)
      #expect(r.code == 0 && r.stdout == "", "\(c)")
    }
    let heavy = Self.hookInput(["car", "go build"].joined())
    let r = try sh(heavy, native)
    #expect(try JSON.parse(r.stdout)["hookSpecificOutput"]["permissionDecision"] == "deny")
    let stale = r0.dir + "/stale"
    try Data([0xCF, 0xFA, 0xED, 0xFE] + [UInt8](repeating: 0, count: 60)).write(to: URL(fileURLWithPath: stale))
    chmod(stale, 0o755)
    let fallback = try sh(heavy, ["HEADROOM_BIN": stale])
    #expect(fallback.code == 0)
    let decision = fallback.stdout.isEmpty ? JSON.null : try JSON.parse(fallback.stdout)["hookSpecificOutput"]["permissionDecision"]
    #expect(decision.isNull || decision == "deny")
  }

  @Test("own temp folder: short path, kept when not empty, removed by a later run after tmpKeepHours, removed at once when empty") func ownTmp() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    let r = try r0.run(["run", "--", "sh", "-c", "head -c 2000000 /dev/zero > \"$TMPDIR/x.bin\""])
    #expect(r.code == 0, "\(r.stderr)")
    let row = try r0.ledger().last!
    #expect([row["tmp_left_mb"], row["tmp_files"], row["tmp_at_least"], row["tmp_state"]] == [2, 1, 0, "kept"])
    let tmpPath = row["tmp_path"].jsText
    #expect(URL(fileURLWithPath: tmpPath).deletingLastPathComponent().path == r0.env["HEADROOM_TMP_ROOT"]!)
    #expect(re("^j\\d+-[0-9a-z]{1,3}$").test(basename(tmpPath)))
    #expect(r.stderr.contains("left 2 MB in 1 temp file, kept 24h at \(tmpPath),"), "\(r.stderr)")
    #expect(!r.stderr.contains("attention"))
    #expect(FileManager.default.fileExists(atPath: tmpPath + "/x.bin"))
    let db = try Store.open(r0.state)
    try db.prepare("UPDATE ledger SET ended_at = ? WHERE id = ?").run(.string(isoString(nowMs() - 25 * 3600e3)), row["id"])
    db.close()
    #expect(try r0.run(["run", "--", "true"]).code == 0)
    let until = nowMs() + 5000
    while FileManager.default.fileExists(atPath: tmpPath) && nowMs() < until { usleep(20_000) }
    #expect(!FileManager.default.fileExists(atPath: tmpPath))
    let empty = try r0.ledger().last!
    #expect(empty["tmp_state"] == "removed")
    #expect(!FileManager.default.fileExists(atPath: empty["tmp_path"].jsText))
    _ = try r0.run(["run", "--no-own-tmp", "--", "true"])
    #expect(try r0.ledger().last!["tmp_state"] == .null)
  }

  @Test("--keep-tmp keeps the folder, residue lists it, --clean-headroom-tmp removes it") func keepTmp() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    let r = try r0.run(["run", "--keep-tmp", "--", "sh", "-c", "head -c 1000000 /dev/zero > \"$TMPDIR/x.bin\""])
    #expect(r.code == 0, "\(r.stderr)")
    let row = try r0.ledger().last!
    #expect(row["tmp_state"] == "kept (--keep-tmp)")
    #expect(FileManager.default.fileExists(atPath: row["tmp_path"].jsText))
    #expect(r.stderr.contains("left 1 MB in 1 temp file, kept (--keep-tmp) at \(row["tmp_path"].jsText)"), "\(r.stderr)")
    #expect(re("headroom: attention: temp folder kept on disk: ").test(r.stderr))
  }

  @Test("growth of the working folder") func growth() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    let cwd = r0.dir + "/work"
    try FileManager.default.createDirectory(atPath: cwd, withIntermediateDirectories: true)
    let r = try r0.run(["run", "--", "sh", "-c", "head -c 1000000 /dev/zero > y.bin"], cwd: cwd)
    #expect(r.code == 0, "\(r.stderr)")
    let row = try r0.ledger().last!
    #expect(row["cwd_grew_mb"].jsNum >= 0.9 && row["cwd_grew_mb"].jsNum <= 1.2, "\(row["cwd_grew_mb"])")
    #expect(r.stderr.contains("folder grew 1 MB"), "\(r.stderr)")
    let m = try JSON.parse(row["measure_ms"].jsText)
    #expect(m["duBefore"].jsNum >= 0 && m["duAfter"].jsNum >= 0 && m["walk"].jsNum >= 0)
  }

  @Test("stdout is the command's alone; --quiet and HEADROOM_QUIET=1 drop the report lines") func quiet() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    let print = ["sh", "-c", "echo x"]
    let r = try r0.run(["run", "--"] + print)
    #expect(r.code == 0 && r.stdout == "x\n")
    #expect(r.stderr.hasPrefix("headroom: other took "))
    let q = try r0.run(["run", "--quiet", "--"] + print)
    #expect(q.code == 0 && q.stdout == "x\n" && q.stderr == "")
    let e = try r0.run(["run", "--"] + print, ["HEADROOM_QUIET": "1"])
    #expect(e.code == 0 && e.stdout == "x\n" && e.stderr == "")
    let f = try r0.run(["run", "--quiet", "--", "false"])
    #expect(f.code == 1 && f.stdout == "" && f.stderr == "")
  }

  @Test("fail open: an unusable state folder still runs the command with its output and exit code") func failOpenState() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    try Data("x".utf8).write(to: URL(fileURLWithPath: r0.dir + "/afile"))
    let bad = ["HEADROOM_STATE": r0.dir + "/afile/state"]
    for extra in [[], ["--quiet"]] {
      let r = try r0.run(["run"] + extra + ["--", "sh", "-c", "echo out; exit 3"], bad)
      #expect(r.code == 3, "\(r.stderr)")
      #expect(r.stdout == "out\n")
      #expect(re("^headroom: not measuring this run \\(Headroom's state database could not be opened: ENOTDIR[^\\n]*\\); running the command anyway\\n$").test(r.stderr), "\(r.stderr)")
    }
    #expect(try r0.run(["run", "--", "no-such-command-headroom"], bad).code == 127)
  }

  @Test("a job row deleted while waiting keeps its place in line") func failOpenDeleted() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    let db = try Store.open(r0.state)
    let now = nowMs()
    let blocker = try db.prepare("INSERT INTO jobs (state, type, heavy, pid, arrived_at, started_at, heartbeat) VALUES ('running', 'rust-build', 1, ?, ?, ?, ?)")
      .run(.number(Double(getpid())), .number(now), .number(now), .number(now)).lastInsertRowid
    let s = try r0.start(["run", "--type", "bench", "--", "sh", "-c", "exit 4"])
    var gone = 0
    for _ in 0..<100 where gone == 0 {
      usleep(100000)
      gone = try db.prepare("DELETE FROM jobs WHERE state = 'waiting' AND type = 'bench'").run().changes
    }
    #expect(gone == 1)
    try db.prepare("DELETE FROM jobs WHERE id = ?").run(.number(Double(blocker)))
    db.close()
    let err = s.finish()
    #expect(s.p.terminationStatus == 4, "\(err)")
    #expect(try r0.ledger().map { $0["exit_code"] } == [4])
  }

  @Test("SIGTERM to headroom run stops the command too, records the run and exits 143") func sigterm() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    let s = try r0.start(["run", "--", "sleep", "30"])
    let p = s.p
    let db = try Store.open(r0.state)
    var child: JSON = .null
    for _ in 0..<100 where child.isNull {
      usleep(100000)
      child = try db.prepare("SELECT child_pid FROM jobs WHERE pid = ? AND child_pid IS NOT NULL").get(.number(Double(p.processIdentifier)))?["child_pid"] ?? .null
    }
    db.close()
    #expect(!child.isNull, "command started")
    let t0 = nowMs()
    p.terminate()
    let err = s.finish()
    #expect(nowMs() - t0 < 5000)
    #expect(p.terminationStatus == 143, "\(err)")
    #expect(child.isNull || kill(pid_t(child.jsNum), 0) != 0, "command process gone")
    #expect(err.hasPrefix("headroom: stopped by SIGTERM sent to headroom run (for example a command timeout); the command was stopped too\n"), "\(err)")
    let row = try r0.ledger().last!
    #expect([row["status"], row["exit_code"], row["signal"], row["stopped_by"], row["left_alive"]] == ["done", 143, "SIGTERM", "SIGTERM", 0])
  }

  @Test("incident 944: a job stuck while Headroom jobs run says so, names who holds memory and its options, even with --quiet") func incident944() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    let sub = r0.dir + "/stuck"
    try FileManager.default.createDirectory(atPath: sub + "/state/sessions", withIntermediateDirectories: true)
    try Data("4242\t/nowhere/abc12345-0000.jsonl\t/tmp/ios\n".utf8).write(to: URL(fileURLWithPath: sub + "/state/sessions/abc12345-0000"))
    var fake = try JSON.parse(Self.HEALTHY)["readings"]
    fake["memory"]["freePercent"] = 30
    fake["memory"]["availableMB"] = 2622
    fake["memory"]["pressureLevel"] = 2
    fake["processes"]["groups"] = ["memory": [["name": "Simulator", "count": 1, "mb": 1400, "cpu": 5], ["name": "node", "count": 3, "mb": 700, "cpu": 9], ["name": "claude", "count": 1, "mb": 600, "cpu": 5]], "cpu": []]
    fake["agentProcs"] = [
      ["pid": 4242, "ppid": 1, "ageS": 600, "cpuS": 10, "pcpu": 5, "rssMB": 600, "name": "claude"],
      ["pid": 4250, "ppid": 4242, "ageS": 300, "cpuS": 10, "pcpu": 5, "rssMB": 500, "name": "node"],
    ]
    try Data((["readings": fake] as JSON).stringify().utf8).write(to: URL(fileURLWithPath: sub + "/fake.json"))
    let hold = try Store.open(sub + "/state")
    let t = nowMs()
    try hold.prepare("INSERT INTO jobs (state, type, heavy, label, project, pid, pid_start, arrived_at, started_at, heartbeat, foot_mb) VALUES ('running', 'other', 0, 'holder', 'p', ?, ?, ?, ?, ?, 0)")
      .run(.number(Double(getpid())), JSON(Native.startTime(getpid())), .number(t), .number(t), .number(t))
    hold.close()
    let r = try r0.run(["run", "--quiet", "--type", "xcode", "--max-wait", "1", "--", "true"], ["HEADROOM_STATE": sub + "/state", "HEADROOM_FAKE_READING": sub + "/fake.json"])
    #expect(r.code == 75, "\(r.stderr)")
    let lines = r.stderr.components(separatedBy: "\n")
    #expect(lines.count >= 4, "\(r.stderr)")
    if lines.count >= 4 {
      #expect(re("^headroom: stuck: needs 3\\.0 GB \\(guess[^)]*\\), room 1\\.2 GB even after Headroom jobs end$").test(lines[0]), "\(r.stderr)")
      #expect(lines[1] == "headroom: held by: Simulator 1.4 GB, claude 600 MB (session abc12345), node 500 MB (session abc12345)")
      #expect(lines[2] == "headroom: options: stop this, rerun with --force after \"run\"; use fewer workers; stop your own leftovers")
      #expect(re("^headroom: gave up after .* stuck, too big even after Headroom jobs end: stuck: needs 3000 MB").test(lines[3]), "\(r.stderr)")
    }
    let db = try Store.open(sub + "/state")
    defer { db.close() }
    let m = try db.prepare("SELECT free_pct, swap_mb, pressure FROM memhist ORDER BY at DESC").get()!
    #expect([m["free_pct"], m["swap_mb"], m["pressure"]] == [30, 100, 2])
    #expect(try db.prepare("SELECT COUNT(*) AS n FROM shadow").get()!["n"] == 0)
  }

  @Test("run --priority without a value fails like Node") func priorityMissing() throws {
    let r0 = try Self.runEnv()
    defer { try? FileManager.default.removeItem(atPath: r0.dir) }
    for args in [["run", "--priority"], ["run", "--priority", "--"]] {
      let r = try r0.run(args)
      #expect(r.code == 2 && r.stderr == "headroom: run needs a command after --\n", "\(args)")
    }
    for args in [["run", "--priority", "--", "true"], ["run", "--priority", "1.5", "--", "true"], ["run", "--priority", "--force", "--", "true"]] {
      let r = try r0.run(args)
      #expect(r.code == 2 && r.stderr == "headroom: --priority needs a whole number\n", "\(args)")
    }
    #expect(try r0.ledger().isEmpty)
  }

  @Test("two processes opening a brand-new database at once both succeed") func openRaceProcesses() throws {
    let root = NSTemporaryDirectory() + "headroom-prace-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: root) }
    for round in 0..<8 {
      let env = ["HEADROOM_STATE": "\(root)/\(round)", "HEADROOM_CONFIG": root + "/none.json"]
      let ps = (0..<3).map { _ -> (Process, Pipe) in
        let p = Process()
        p.executableURL = URL(fileURLWithPath: Self.binary)
        p.arguments = ["notes", "--json"]
        p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }
        let e = Pipe()
        p.standardOutput = FileHandle.nullDevice
        p.standardError = e
        return (p, e)
      }
      for (p, _) in ps { try p.run() }
      for (p, e) in ps {
        let err = String(decoding: e.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        #expect(p.terminationStatus == 0 && err == "", "round \(round): \(err)")
      }
    }
  }

  static func home() throws -> String {
    let home = NSTemporaryDirectory() + "headroom-home-" + UUID().uuidString
    try mkdirp(home + "/.claude")
    try mkdirp(home + "/.codex")
    return home
  }

  static func files(_ dir: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).sorted() }

  @Test("install and uninstall merge hooks into a temp HOME: backup, diff, other hooks kept") func installWrites() throws {
    let home = try Self.home()
    defer { try? FileManager.default.removeItem(atPath: home) }
    let env = ["HOME": home]
    let settings = home + "/.claude/settings.json", codex = home + "/.codex/hooks.json"
    let original = #"{"model":"x","hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo other"}]}]}}"#
    try writeText(settings, original)
    let dry = try Self.headroom(["install", "--dry-run"], env: env)
    #expect(dry.code == 0, "\(dry.stderr)")
    #expect(dry.stdout.contains("--- \(settings)\n+++ \(settings)\n"))
    #expect(dry.stdout.contains("--- /dev/null\n+++ \(codex)\n"))
    #expect(dry.stdout.contains("claude: dry run, \(settings) unchanged"))
    #expect(readText(settings) == original && Self.files(home + "/.claude") == ["settings.json"] && Self.files(home + "/.codex") == [])
    let r = try Self.headroom(["install"], env: env)
    #expect(r.code == 0, "\(r.stderr)")
    let backups = Self.files(home + "/.claude").filter { $0.hasPrefix("settings.json.bak-headroom") }
    #expect(backups == ["settings.json.bak-headroom"])
    #expect(readText(home + "/.claude/" + backups[0]) == original)
    let hooks = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path + "/hooks"
    let want = Hook.mergeHooks(try JSON.parse(original), Hook.hookConfig(hooks, "claude"), hooks)
    #expect(try JSON.parse(readText(settings) ?? "") == want)
    #expect(try JSON.parse(readText(settings) ?? "")["hooks"]["PreToolUse"].array.first?["hooks"][0]["command"] == "echo other")
    #expect(try JSON.parse(readText(codex) ?? "") == Hook.hookConfig(hooks, "codex"))
    #expect(r.stdout.contains("claude: wrote \(settings), backup \(settings).bak-headroom\n"))
    #expect(r.stdout.contains("codex: wrote \(codex)\n") || r.stdout.hasSuffix("codex: wrote \(codex)\n"))
    let again = try Self.headroom(["install"], env: env)
    #expect(again.code == 0 && again.stdout.contains("already has Headroom's hooks, unchanged"))
    #expect(Self.files(home + "/.claude").count == 2)
    let un = try Self.headroom(["uninstall", "--claude"], env: env)
    #expect(un.code == 0, "\(un.stderr)")
    #expect(un.stdout.contains("-    \"SessionStart\": ["))
    #expect(try JSON.parse(readText(settings) ?? "") == JSON.parse(original))
    #expect(Self.files(home + "/.claude") == ["settings.json", "settings.json.bak-headroom"])
    #expect(try JSON.parse(readText(codex) ?? "") == Hook.hookConfig(hooks, "codex"))
    let uc = try Self.headroom(["uninstall", "--codex"], env: env)
    #expect(uc.code == 0 && uc.stdout.contains("codex: removed \(codex)"), "\(uc.stdout)")
    #expect(Self.files(home + "/.codex") == [])
    #expect(try Self.headroom(["install", "--bogus"], env: env).code == 2)
  }

  @Test("install refuses a second copy next to a Headroom or Gate hook from elsewhere, and skips Claude when the plugin is on") func installRefuses() throws {
    let home = try Self.home()
    defer { try? FileManager.default.removeItem(atPath: home) }
    let env = ["HOME": home]
    let settings = home + "/.claude/settings.json", codex = home + "/.codex/hooks.json"
    let gate = #"{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"node \"/opt/Gate/gate.mjs\" hook"}]}]}}"#
    try writeText(settings, gate)
    let r = try Self.headroom(["install", "--claude"], env: env)
    #expect(r.code == 2)
    #expect(r.stderr.contains("not adding a second copy:\n  PreToolUse: node \"/opt/Gate/gate.mjs\" hook"), "\(r.stderr)")
    #expect(readText(settings) == gate && Self.files(home + "/.claude") == ["settings.json"])
    let other = #"{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"sh \"/old/headroom/hooks/session-start.sh\""}]}]}}"#
    try writeText(codex, other)
    let c = try Self.headroom(["install", "--codex"], env: env)
    #expect(c.code == 2 && c.stderr.contains("SessionStart: sh \"/old/headroom/hooks/session-start.sh\""))
    #expect(readText(codex) == other)
    let plugin = #"{"enabledPlugins":{"headroom@headroom":true}}"#
    try writeText(settings, plugin)
    let p = try Self.headroom(["install", "--claude"], env: env)
    #expect(p.code == 0 && p.stdout.contains("claude: plugin headroom@headroom is on"))
    #expect(readText(settings) == plugin)
    let u = try Self.headroom(["uninstall", "--codex"], env: env)
    #expect(u.code == 0 && u.stdout.contains("has no Headroom hooks, unchanged") && u.stdout.contains("left alone: SessionStart"))
    try writeText(settings, "{not json")
    #expect(try Self.headroom(["install", "--claude"], env: env).code == 2)
    #expect(readText(settings) == "{not json")
  }

}
