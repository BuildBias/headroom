import Foundation
import HeadroomCore

enum HookCommand {
  static let tellRe = re("^headroom: [\\w .,;:()'+?-]{1,200}$")

  static func input() -> [UInt8] {
    var out: [UInt8] = [], part = [UInt8](repeating: 0, count: 1 << 16)
    while isatty(0) == 0 {
      let n = read(0, &part, part.count)
      if n < 0 && errno == EINTR { continue }
      if n <= 0 { break }
      out += part[..<n]
    }
    return out
  }

  static func run(_ c: CLI) {
    let door = c.flags.first, dir = Store.stateDir(), event = Event(input()), sid = Tell.validSid(event?["session_id"].asString)
    let name = door.flatMap { ["pretool.sh": "PreToolUse", "session-start.sh": "SessionStart"][$0] } ?? event?["hook_event_name"].asString ?? ""
    signal(SIGPIPE, SIG_IGN)
    func say(_ out: JSON?) { if let out { c.out(out.stringify()) } }
    switch name {
    case "SessionStart": c.out(Start.lines("\"\(CommandLine.arguments[0])\"", dir, sid).joined(separator: "\n"))
    case "PostToolUse", "PostToolUseFailure", "SubagentStart", "SubagentStop", "Notification", "SessionEnd":
      guard let event, let sid else { return }
      Record.event(dir, sid, name, event)
      let agent = event.agent
      if name.hasPrefix("Post") { say(Hook.context(Tell.told(dir, sid, agent), name)) }
      if name == "SubagentStop", let agent { Tell.handBack(dir, sid, agent) }
    case "UserPromptSubmit":
      if let sid { say(Hook.context(Tell.told(dir, sid, nil), name)) }
    case "Stop":
      guard let sid else { return }
      let lines = Wait.lines(dir, sid, seconds: Double(c.flags.last.flatMap { UInt32($0) } ?? 0))
      if lines.isEmpty { return }
      c.err(lines.joined(separator: "\n") + "\n")
      c.exitCode = 2
    default:
      if door != nil && name != "PreToolUse" { return }
      var tell = (Env.get("HEADROOM_TELL") ?? "").components(separatedBy: "\\n").filter { tellRe.test($0) }
      if door != nil, let event, let sid {
        Record.call(dir, sid, event)
        tell = Tell.told(dir, sid, event.caller)
      }
      guard let event, door == nil || Hook.wakes(event) else { return say(Hook.context(tell)) }
      do { say(try Hook.answer(event.question, c.limits, c.types, tell: tell)) } catch { say(Hook.context(tell)) }
    }
  }
}
