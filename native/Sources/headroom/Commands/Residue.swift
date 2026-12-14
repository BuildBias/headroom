import HeadroomCore

enum ResidueCommand {
  static func run(_ c: CLI) throws {
    let db = try Store.open()
    if c.flags.contains("--clean-headroom-tmp") {
      let r = try Residue.clean(db, c.limits)
      c.say(r, Residue.cleanText(r))
    } else {
      let data: JSON = ["root": .string(Store.tmpRoot()), "kept": .array(try Residue.keptFolders(db, c.limits)), "byType": .array(try Residue.leftByType(db)), "tmp": Residue.oldTmp(c.limits)]
      c.say(data, Residue.residueText(data))
    }
  }
}
