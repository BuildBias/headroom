import Foundation
import Testing
@testable import HeadroomCore

fileprivate let ROOT = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
fileprivate let SID = "5e5510aa-1234-4cde-9abc-1234567890ab"

fileprivate var binary: String { builtBinary }

fileprivate func tmp() throws -> String {
  let d = NSTemporaryDirectory() + "headroom-install-" + UUID().uuidString
  try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
  return d
}

fileprivate func put(_ p: String, _ text: String) throws { try Data(text.utf8).write(to: URL(fileURLWithPath: p)) }
fileprivate func mkdir(_ p: String) throws { try FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true) }
fileprivate func list(_ p: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: p)) ?? []).sorted() }
fileprivate func appSupport(_ home: String) -> String { home + "/Library/Application Support/Headroom" }

fileprivate struct Out { var status: Int32; var stdout: String; var stderr: String }

fileprivate func clean(_ extra: [String: String]) -> [String: String] {
  var env = ProcessInfo.processInfo.environment
  env["HEADROOM_NODE"] = "/nonexistent/node"
  env["HEADROOM_NO_FETCH"] = "1"
  for k in ["HEADROOM_STATE", "HEADROOM_CONFIG"] where extra[k] == nil { env[k] = nil }
  for (k, v) in extra { env[k] = v }
  return env
}

fileprivate func spawn(_ exe: String, _ args: [String], env: [String: String], input: String = "") throws -> Out {
  let p = Process()
  p.executableURL = URL(fileURLWithPath: exe)
  p.arguments = args
  p.environment = env
  let i = Pipe(), o = Pipe(), e = Pipe()
  p.standardInput = i
  p.standardOutput = o
  p.standardError = e
  try p.run()
  bound(p)
  i.fileHandleForWriting.write(Data(input.utf8))
  try i.fileHandleForWriting.close()
  var out = Data(), err = Data()
  let g = DispatchGroup()
  g.enter()
  DispatchQueue.global().async { out = o.fileHandleForReading.readDataToEndOfFile(); g.leave() }
  err = e.fileHandleForReading.readDataToEndOfFile()
  g.wait()
  p.waitUntilExit()
  return Out(status: p.terminationStatus, stdout: String(decoding: out, as: UTF8.self), stderr: String(decoding: err, as: UTF8.self))
}

@Suite struct InstallTests {
  @Test("state lives in Application Support unless HEADROOM_STATE says otherwise") func stateDir() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let home = dir + "/home"
    #expect(Store.stateDir(["HOME": home]) == appSupport(home))
    #expect(Store.stateDir(["HOME": home, "HEADROOM_STATE": dir + "/elsewhere"]) == dir + "/elsewhere")
  }

  @Test("config is read from the state folder first, then beside headroom.mjs, HEADROOM_CONFIG over both") func config() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let state = dir + "/cfg-state"
    try mkdir(state)
    let beside = Paths.ROOT + "/headroom.config.json"
    #expect(Paths.configFile(["HEADROOM_STATE": state]) == (FileManager.default.fileExists(atPath: beside) ? beside : state + "/headroom.config.json"))
    try put(state + "/headroom.config.json", "{\"stop\":{\"diskFreeGB\":77}}")
    let inState = Paths.configFile(["HEADROOM_STATE": state])
    #expect(inState == state + "/headroom.config.json")
    #expect(Limits.loadLimits(inState)["stop"]["diskFreeGB"] == 77)
    let own = dir + "/own.json"
    try put(own, "{\"stop\":{\"diskFreeGB\":66}}")
    let chosen = Paths.configFile(["HEADROOM_STATE": state, "HEADROOM_CONFIG": own])
    #expect(chosen == own)
    #expect(Limits.loadLimits(chosen)["stop"]["diskFreeGB"] == 66)
  }

  @Test("hook scripts default to the Application Support state folder") func hookScripts() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let home = dir + "/hook-home"
    let state = appSupport(home)
    try mkdir(state)
    try put(state + "/notes.txt", "note from another agent\n")
    let start = try spawn("/bin/sh", [ROOT + "/hooks/session-start.sh"], env: clean(["HOME": home]))
    #expect(start.status == 0)
    #expect(start.stdout.contains("note from another agent"))
    #expect(start.stdout.contains("node \"\(ROOT)/headroom.mjs\" run -- <command>"))
    let native = clean(["HOME": home, "HEADROOM_NODE": "", "HEADROOM_BIN": binary])
    #expect(try spawn("/bin/sh", [ROOT + "/hooks/session-start.sh"], env: native).stdout.contains("note from another agent"))
    let input = (["session_id": .string(SID), "hook_event_name": "PreToolUse", "tool_input": ["command": "ls", "description": "list"], "tool_use_id": "toolu_1"] as JSON).stringify()
    #expect(try spawn("/bin/sh", [ROOT + "/hooks/pretool.sh"], env: native, input: input).status == 0)
    #expect(list(state + "/now") == [SID])
    let ev = (["session_id": .string(SID), "hook_event_name": "PostToolUse", "tool_use_id": "toolu_1"] as JSON).stringify()
    #expect(try spawn("/bin/bash", [ROOT + "/hooks/event.sh"], env: native, input: ev).status == 0)
    #expect(list(state + "/events") == [SID])
  }

  @Test("hooks/hooks.json is the Claude Code hook config, every command points at a file in the repo") func hooksJson() throws {
    let file = try JSON.parse(try String(contentsOfFile: ROOT + "/hooks/hooks.json", encoding: .utf8))
    let printed = try spawn(binary, ["install", "--print", "claude"], env: clean([:]))
    #expect(printed.status == 0)
    let plugin = printed.stdout.replacingOccurrences(of: "\"\(ROOT)/hooks/", with: "\"${CLAUDE_PLUGIN_ROOT}/hooks/")
    #expect(file == (try JSON.parse(plugin)))
    let commands = file["hooks"].entries.flatMap { $0.value.array }.flatMap { $0["hooks"].array.map { $0["command"].jsText } }
    #expect(commands.count >= 8)
    for c in commands {
      let m = re("^(?:sh|bash) \"\\$\\{CLAUDE_PLUGIN_ROOT\\}\\/(hooks\\/[\\w-]+\\.sh)\"(?: \\d+)?$").exec(c)
      #expect(m != nil, "\(c)")
      if let m { #expect(FileManager.default.fileExists(atPath: ROOT + "/" + m[1]!), "\(m[1]!)") }
    }
    let state = try tmp()
    defer { try? FileManager.default.removeItem(atPath: state) }
    for (event, groups) in file["hooks"].entries where groups[0]["hooks"][0]["command"].jsText.contains("event.sh") {
      let input = (["session_id": .string(SID), "hook_event_name": .string(event)] as JSON).stringify()
      _ = try spawn("/bin/bash", [ROOT + "/hooks/event.sh"], env: clean(["HEADROOM_STATE": state, "HEADROOM_NODE": "", "HEADROOM_BIN": binary]), input: input)
      #expect(Sessions.parseEvents(readText(state + "/events/" + SID)).last?["event"].asString == event)
    }
    let p = try JSON.parse(try String(contentsOfFile: ROOT + "/.claude-plugin/plugin.json", encoding: .utf8))
    let market = try JSON.parse(try String(contentsOfFile: ROOT + "/.claude-plugin/marketplace.json", encoding: .utf8))
    #expect(p["name"] == "headroom")
    #expect(market["name"] == "headroom")
    #expect(JSON(market["plugins"].array.map { [$0["name"], $0["source"]] as JSON }) == [["headroom", "./"]])
  }

  @Test("install --print codex --into merges Headroom hooks, keeps others, runs twice the same") func into() throws {
    let dir = try tmp()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let file = dir + "/hooks.json"
    let other: JSON = ["matcher": "Bash", "hooks": [["type": "command", "command": "other-tool"]]]
    try put(file, (["keep": 1, "hooks": ["PreToolUse": [other], "Stop": [other]]] as JSON).stringify())
    func run(_ args: [String]) throws -> Out { try spawn(binary, ["install"] + args, env: clean([:])) }
    let once = try run(["--print", "codex", "--into", file])
    #expect(once.status == 0, "\(once.stderr)")
    let merged = try JSON.parse(once.stdout)
    #expect(merged["keep"] == 1)
    #expect(merged["hooks"]["Stop"] == [other])
    #expect(merged["hooks"]["PreToolUse"][0] == other)
    #expect(merged["hooks"]["PreToolUse"][1]["matcher"] == "^Bash$")
    #expect(!merged["hooks"].has("Notification"))
    try put(file, once.stdout)
    #expect(try JSON.parse(try run(["--print", "codex", "--into", file]).stdout) == merged)
    let codex = try JSON.parse(try run(["--print", "codex"]).stdout)
    #expect(try JSON.parse(try run(["--print", "claude"]).stdout)["hooks"]["PreToolUse"][0]["matcher"] == "Bash")
    #expect(try JSON.parse(try run(["--print", "codex", "--into", dir + "/none.json"]).stdout) == codex)
    try put(file, once.stdout)
    #expect(try JSON.parse(try run(["--print", "codex", "--into", file, "--remove"]).stdout) == ["keep": 1, "hooks": ["PreToolUse": [other], "Stop": [other]]])
    try put(file, "{ broken")
    #expect(try run(["--print", "codex", "--into", file]).status == 2)
    #expect(try run(["--print", "--into", file]).status == 2)
    try put(file, "{}")
    #expect(try JSON.parse(try run(["--print", "codex", "--into", file]).stdout) == codex)
  }
}
