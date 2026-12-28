import HeadroomCore

enum NotesCommand {
  static func run(_ c: CLI) throws {
    let everything = c.flags.contains("--everything")
    let f = try Link.facts(["notes": true, "everything": .bool(everything), "project": .string(c.here)]), list = f["notes"].array, now = f["now"].jsNum
    c.say(.array(list.map { Notes.noteJson($0, now) }),
          list.isEmpty ? "no active notes\(everything ? "" : " for \(c.here) or the whole Mac"); post one: headroom note \"<text>\"" : list.map { Notes.listLine($0, now) }.joined(separator: "\n"))
  }
}
