import Foundation

public enum Start {
  static let FRESH_S = 540.0

  public static func lines(_ headroom: String, _ dir: String, _ sid: String?) -> [String] {
    var out = [
      "Headroom is active: it tells the agents on this Mac what they can run now and what runs cost, and queues heavy work so memory and disk do not run out.",
      "Other agents on this Mac run builds, tests and benches you can't see; run side by side, they crash the Mac, fail builds and skew test and benchmark results.",
      "Run heavy commands (tests, builds, sweeps, benches) through: \(headroom) run -- <command> (it reports time, memory, CPU, disk and files left behind).",
      "Before: \(headroom) plan -- <command> (cost now). After: \(headroom) last (what your runs cost). Who runs and waits: \(headroom) board. What fits now: \(headroom) room.",
      "Headroom never stops or kills your commands; if your own command timeout hits, the run is stopped with it and recorded (headroom last).",
    ]
    let last = joinPath(dir, "last.txt")
    if let m = Sessions.mtime(last), nowMs() - m <= FRESH_S * 1000, let text = readText(last) { out.append("Last reading: \(text.components(separatedBy: "\n")[0])") }
    out += (readText(joinPath(dir, "notes.txt")) ?? "").components(separatedBy: "\n").filter { !$0.isEmpty }.prefix(5)
    if let sid { out += (Tell.take(joinPath(dir, Idle.TELL_DIR, sid)) ?? []).filter { $0.hasPrefix(Tell.PREFIX) } }
    return out + ["Warn other agents about a broken folder or a long job: \(headroom) note \"<text>\""]
  }
}
