import HeadroomCore

let commands: [String: (CLI) throws -> Void] = [
  "status": StatusCommand.run,
  "check": CheckCommand.run,
  "reading": ReadingCommand.run,
  "run": RunCommand.run,
  "keep": { c in
    guard c.flags.contains("--address") else { Serve.main() }
    c.out(try Link.address())
  },
  "board": BoardCommand.run,
  "room": RoomCommand.run,
  "ledger": LedgerCommand.run,
  "last": LastCommand.run,
  "plan": PlanCommand.run,
  "note": NoteCommand.run,
  "notes": NotesCommand.run,
  "residue": ResidueCommand.run,
  "procs": ProcsCommand.run,
  "shadow": ShadowCommand.run,
  "hook": HookCommand.run,
  "view": ViewCommand.run,
  "place": PlaceCommand.run,
  "install": InstallCommand.run,
  "uninstall": InstallCommand.uninstall,
]
