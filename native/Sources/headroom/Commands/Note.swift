import HeadroomCore

enum NoteCommand {
  static func run(_ c: CLI) throws {
    let done = c.opt("--done")
    let db = try Store.open()
    if c.flags.contains("--done") {
      if !re("^\\d+$").test(done ?? "") {
        c.fail("note --done needs a note id (headroom notes lists them)")
      } else if try Notes.remove(db, .number(Double(done!) ?? .nan)) > 0 {
        try Notes.writeFile(db)
        c.out("note #\(done!) removed")
      } else {
        try Notes.touch(db)
        c.err("headroom: no active note #\(done!) (headroom notes lists them)\n")
        c.exitCode = 1
      }
      return
    }
    let takes = ["--for", "--session"]
    let words = c.flags.enumerated().filter { i, f in f != "--all" && !takes.contains(f) && !(i > 0 && takes.contains(c.flags[i - 1])) }.map(\.element)
    let check = Notes.checkNote(.string(words.joined(separator: " ")), JSON(c.opt("--for")))
    if check["error"].truthy { return c.fail(check["error"].jsText) }
    try Notes.touch(db)
    let n = try Notes.post(db, text: check["text"].jsText, hours: check["hours"].jsNum, project: c.flags.contains("--all") ? .null : .string(c.here),
                           session: Notes.cleanSession(JSON(c.opt("--session"))))
    try Notes.writeFile(db)
    let at = n["expiresAt"].jsNum
    let t = localTime(at)
    let clock = "\(String(t.hours).padStart(2, "0")):\(String(t.minutes).padStart(2, "0"))"
    let hours = check["hours"].jsNum
    let scope = n["project"].isNull ? "the whole Mac" : "project \(n["project"])"
    c.out("note #\(n["id"]) posted for \(scope); expires in \(Format.span(hours * 3600)) (\(clock)\(hours >= 24 ? " on \(isoString(at).jsSlice(0, 10))" : "")); remove it early: headroom note --done \(n["id"])")
  }
}
