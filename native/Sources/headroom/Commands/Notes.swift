import HeadroomCore

enum NotesCommand {
  static func run(_ c: CLI) throws {
    let db = try Store.open()
    try Notes.touch(db)
    let now = nowMs()
    let everything = c.flags.contains("--everything")
    let list = try Notes.active(db, project: .string(c.here), everything: everything, now: now)
    c.say(.array(list.map { Notes.noteJson($0, now) }),
          list.isEmpty ? "no active notes\(everything ? "" : " for \(c.here) or the whole Mac"); post one: headroom note \"<text>\"" : list.map { Notes.listLine($0, now) }.joined(separator: "\n"))
  }
}
