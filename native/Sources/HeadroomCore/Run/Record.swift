import Foundation

public enum Record {
  static let MARKS = [("tool_use_id", "u"), ("agent_id", "a"), ("agent_type", "t"), ("notification_type", "n")]
  static let unsafePath = re("[\"\\\\\\u0000-\\u001f\\u007f-\\u009f\\u2028\\u2029]")

  static func add(_ file: String, _ text: String, past: Int, last: Int, also: [String] = []) {
    var fd = open(file, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0o666)
    if fd < 0, (try? mkdirp((file as NSString).deletingLastPathComponent)) != nil { fd = open(file, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0o666) }
    if fd < 0 { return }
    defer { close(fd) }
    let line = "\(jsNumber((nowMs() / 1000).rounded(.down))) \(getppid()) \(text)\n"
    _ = Array(line.utf8).withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
    if getpid() % 10 == 0 && lseek(fd, 0, SEEK_END) > past { trim(file, last, also) }
  }

  static func trim(_ file: String, _ last: Int, _ also: [String]) {
    guard let lines = readText(file)?.components(separatedBy: "\n").dropLast() else { return }
    let kept = lines.enumerated().filter { n, l in n >= lines.count - last || also.contains { l.contains($0) } }
    let fd = open(file, O_WRONLY | O_TRUNC | O_CLOEXEC)
    if fd < 0 { return }
    defer { close(fd) }
    _ = Array(kept.map { $0.element + "\n" }.joined().utf8).withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
  }

  public static func event(_ dir: String, _ sid: String, _ name: String, _ e: Event) {
    var marks = MARKS.compactMap { key, mark in e.id(key, "_-.:").map { " \(mark)=\($0)" } }
    if let ms = e["duration_ms"].asDouble, ms >= 0, ms < 1e12 { marks.append(" d=\(jsNumber(ms.rounded(.down)))") }
    if name == "PostToolUseFailure" { marks.append(" f=1") }
    add(joinPath(dir, Sessions.EVENTS_DIR, sid), "\(name)\t:\(marks.joined())", past: 32768, last: 300, also: [" Subagent", " SessionEnd"])
  }

  public static func call(_ dir: String, _ sid: String, _ e: Event) {
    let agent = e.caller, print = e.input("command").asString.map { " \(Shell.print($0))" } ?? ""
    let name = String(String.UnicodeScalarView((e.written("description") ?? "").unicodeScalars.lazy.filter { $0.properties.generalCategory != .control }.prefix(Now.NAME_LEN)))
    add(joinPath(dir, Now.NOW_DIR, sid), "\(name)\t: =\(e.id("tool_use_id") ?? "-") \(agent ?? "-") \(e.input("run_in_background") == true ? 1 : 0)\(print)", past: 16384, last: 100)
    session(dir, sid, e, isMain: agent == nil)
  }

  static func session(_ dir: String, _ sid: String, _ e: Event, isMain: Bool) {
    let file = joinPath(dir, Sessions.SESSIONS_DIR, sid), known = Sessions.small(file)?.components(separatedBy: "\n")[0] ?? ""
    guard isMain || known.isEmpty, let transcript = e["transcript_path"].asString, transcript.hasPrefix("/"), transcript.hasSuffix(".jsonl") else { return }
    let cwd = e["cwd"].asString ?? "", line = "\(getppid())\t\(transcript)\t\(cwd)"
    if line == known || unsafePath.test(transcript + cwd) { return }
    try? mkdirp(joinPath(dir, Sessions.SESSIONS_DIR))
    try? writeAtomic(file, line + "\n")
  }
}
