import HeadroomCore

enum NoteCommand {
  static func run(_ c: CLI) throws {
    let done = c.opt("--done")
    if c.flags.contains("--done") {
      if !re("^\\d+$").test(done ?? "") {
        c.fail("note --done needs a note id (headroom notes lists them)")
      } else if try Link().ask(["ask": "unnote", "id": .number(Double(done!) ?? .nan)])["found"].truthy {
        c.out("note #\(done!) removed")
      } else {
        c.err("headroom: no active note #\(done!) (headroom notes lists them)\n")
        c.exitCode = 1
      }
      return
    }
    let takes = ["--for", "--session"]
    let words = c.flags.enumerated().filter { i, f in f != "--all" && !takes.contains(f) && !(i > 0 && takes.contains(c.flags[i - 1])) }.map(\.element)
    let check = Notes.checkNote(.string(words.joined(separator: " ")), JSON(c.opt("--for")))
    if check["error"].truthy { return c.fail(check["error"].jsText) }
    let n = try Link().ask([
      "ask": "note", "text": check["text"], "hours": check["hours"], "project": c.flags.contains("--all") ? .null : .string(c.here), "session": Notes.cleanSession(JSON(c.opt("--session"))),
    ])
    let at = n["expiresAt"].jsNum
    let t = localTime(at)
    let clock = "\(String(t.hours).padStart(2, "0")):\(String(t.minutes).padStart(2, "0"))"
    let hours = check["hours"].jsNum
    let scope = n["project"].isNull ? "the whole Mac" : "project \(n["project"])"
    c.out("note #\(n["id"]) posted for \(scope); expires in \(Format.span(hours * 3600)) (\(clock)\(hours >= 24 ? " on \(isoString(at).jsSlice(0, 10))" : "")); remove it early: headroom note --done \(n["id"])")
  }
}
