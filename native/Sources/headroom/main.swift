import Foundation
import HeadroomCore

let USAGE = """
usage: headroom <command>
  status [--json]   what the Mac has left, one line per resource, Headroom's queue, then the verdict
  check             one line: go, light or stop with reasons; exits 0, 10 or 20
  run [--type T] [--label TEXT] [--priority N] [--max-wait SECONDS] [--force] [--session ID] [--env NAME] [--keep-tmp] [--no-own-tmp] [--quiet] -- <command> [args...]
                    wait for a turn, run the command, report what it used and left behind on stderr; exits with the command's code, 75 if --max-wait ran out
  board [--json]    who runs what, who waits and why
  room [--json]     how many more of each type fit right now
  ledger [--json] [--type T]
                    finished runs per type: durations, memory, disk, left behind, estimate basis
  last [N] [--session ID] [--type T] [--json]
                    the last N finished runs (default 5) with every recorded number
  plan [--json] -- <command>
                    type, estimate, whether it would start now and its expected effect; runs nothing
  residue [--json] [--clean-headroom-tmp]
                    files left behind: Headroom's kept temp folders, leftovers per type, old entries in the temp folder
  shadow [--json]   what looser memory rules would have started earlier, and what happened
  procs [--json]    processes hanging around outside Headroom: spinning, forgotten wait loops, long-lived; stops nothing
  note "<text>" [--all] [--for HOURS] [--session ID]
                    warn the other agents: a note for this project (--all: the whole Mac), 4 hours unless --for (at most 72)
  note --done <id>  remove a note (anyone may)
  notes [--json] [--everything]
                    active notes for this project and the whole Mac (--everything: all projects), newest first
  view [--port N] [--stay]
                    a live page on 127.0.0.1 (port 4700): the Mac's resources, Headroom's jobs, what eats the most; read-only, stops after 15 min unused
  hook              PreToolUse hook: reads the agent's JSON on stdin, denies heavy commands with a headroom run line
  install [--claude] [--codex] [--dry-run]
                    add Headroom's hooks to ~/.claude/settings.json and ~/.codex/hooks.json: backup, diff, then write
  uninstall [--claude] [--codex] [--dry-run]
                    take Headroom's hooks out of the same files
  uninstall --all [--purge] [--yes] [--dry-run] [--force]
                    remove Headroom: wait for running jobs, then hooks, plugin, app, command; history stays unless --purge
  install --print [claude|codex] [--into FILE [--remove]]
                    print the hook settings for Claude Code and Codex; with an agent, its JSON only;
                    --into: FILE with Headroom's hooks merged in (--remove: taken out); writes nothing
"""

setvbuf(stdout, nil, _IOFBF, 1 << 16)
let cli = CLI(Array(CommandLine.arguments.dropFirst()))
if let command = commands[cli.cmd] {
  do {
    try command(cli)
  } catch {
    stderrWrite("headroom: \(error)\n")
    cli.exitCode = 1
  }
} else {
  cli.out(USAGE)
  cli.exitCode = ["", "--help", "-h", "help"].contains(cli.cmd) ? 0 : 2
}
fflush(stdout)
exit(cli.exitCode)
