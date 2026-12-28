import HeadroomCore

let commands: [String: (CLI) throws -> Void] = [
  "status": StatusCommand.run,
  "check": CheckCommand.run,
  "reading": ReadingCommand.run,
  "run": RunCommand.run,
  "keep": { _ in Serve.main() },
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
  "install": InstallCommand.run,
  "uninstall": InstallCommand.uninstall,
]
