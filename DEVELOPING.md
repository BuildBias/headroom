# Developing Headroom

## Folder map

- `headroom.mjs`: the CLI; parses flags, calls `lib/`.
- `hooks/pretool.sh`: PreToolUse hook; keyword check in shell built-ins, then `headroom hook`.
- `hooks/session-start.sh`: tells a new session about Headroom, last verdict, notes.
- `hooks/event.sh`: PostToolUse, Subagent, Notification, SessionEnd events into `events/` in the state folder.
- `hooks/hooks.json`: the Claude Code plugin's hooks; equals `hookConfig(PLUGIN_HOOKS)` in `lib/hook.mjs`.
- `.claude-plugin/`: `plugin.json` and `marketplace.json`; bump `version` there to ship a plugin update.
- `SETUP.md`: setup steps for a user's coding agent.
- `app/`: Swift menu bar app (`HeadroomBar.swift`, `Info.plist`, `build.sh`).
- `test/`: `node:test` files; `cases.mjs` holds shared fixtures.
- State folder: `~/Library/Application Support/Headroom` (`HEADROOM_STATE` overrides); SQLite (`headroom.db`) and small text files.

| lib file | role |
| --- | --- |
| `admit.mjs` | who may start now: priority, heavy/light slots, memory, CPU, disk |
| `board.mjs` | data for `board` and the live page |
| `estimate.mjs` | per type and project: duration, memory, disk, cores, basis |
| `format.mjs` | spans, sizes, job names |
| `hints.mjs` | remembers the agent's description for a command |
| `holders.mjs` | top memory users outside Headroom |
| `hook.mjs` | PreToolUse answer, `HOOK_KEYWORDS`, hook config for `install --print` and `hooks/hooks.json` |
| `limits.mjs` | every number; loads `headroom.config.json` |
| `paths.mjs` | state folder, config file lookup |
| `measure.mjs` | swap size, temp folder walk, `du`, quiet stretches |
| `notes.mjs` | notes board |
| `now.mjs` | command names written by `pretool.sh` |
| `procs.mjs` | one `ps` call: agents, their commands, spinning, wait loops |
| `read.mjs` | memory, CPU, disk, battery, thermal, network, processes |
| `recent.mjs` | finished commands per session and subagent |
| `report.mjs` | end-of-run lines, `last`, `ledger` |
| `residue.mjs` | kept temp folders and files left behind |
| `run.mjs` | `headroom run`: queue, wait lines, spawn, sample, record |
| `sessions.mjs` | events and session files into per-session facts |
| `shadow.mjs` | what looser memory rules would have admitted |
| `store.mjs` | SQLite schema, queue, ledger, readings |
| `subwork.mjs` | subagent brief, narration, report |
| `types.mjs` | job types (`SEED`), command parsing, `classify` |
| `verdict.mjs` | `go`, `light` or `stop` from a reading |
| `view.mjs`, `view.html` | live page on 127.0.0.1 and `/api/state` |

## How a run flows

1. Agent calls a shell command; `hooks/pretool.sh` gets the hook JSON.
2. No keyword from `HOOK_KEYWORDS`: exit 0, silent.
3. Keyword: `headroom hook` classifies (`types.mjs`); heavy or busy: deny with a `headroom run` line.
4. `headroom run` joins the queue (`store.mjs`), polls `admit.decide` until admitted.
5. Runs the command without a shell, own `TMPDIR`, samples every 2 s.
6. Records time, peaks, disk, leftovers in the ledger; prints at most 4 `headroom:` lines.
7. Next estimates (`estimate.mjs`) use the ledger.

Fail open: any Headroom error before start runs the command directly.

## Adding a job type

1. Add it to `SEED` in `lib/types.mjs`: `heavy`, `memMB`, `cpu`, `minutes`, `diskMB`, `match`.
2. Add example commands to `SEED_CASES` in `test/cases.mjs`.
3. Command lacks every `HOOK_KEYWORDS` entry: add a keyword to `lib/hook.mjs` and the `case` in `hooks/pretool.sh`.
4. Icon: `TYPE_ICON` in `lib/view.html`, `typeSymbol` in `app/HeadroomBar.swift`.

Personal types belong in `headroom.config.json` (gitignored), same fields.

## Changing limits

- Defaults: `defaults` in `lib/limits.mjs` (`stop`, `light`, `queue`, `hold`).
- Overrides: `headroom.config.json`, merged per section by `mergeLimits`.
- Config file: `HEADROOM_CONFIG`, else the state folder, else beside `headroom.mjs`; the first found wins.
- Limits follow measurements: change a number with the run data that shows why.

## Menu bar app

- `sh app/build.sh` builds `app/build/Headroom.app` (swiftc, ad-hoc signed).
- Finds the tool folder: `HEADROOM_DIR`, up from the app, newest Claude plugin cache, `~/.headroom/headroom`.
- Finds node: `HEADROOM_NODE`, login shell `PATH`, Homebrew, `/usr/local`, newest nvm.
- Runs `headroom view --port 0` and shows the page in a panel.
- Battery hold menu writes `hold.batteryPercent` to the config file the CLI reads.

## Tests

```sh
node --test test/*.test.js
```

Test env: `HEADROOM_STATE`, `HEADROOM_FAKE_READING`, `HEADROOM_VM_DIR`, `HEADROOM_POLL_SECONDS`, `HEADROOM_TMP_ROOT`,
`HEADROOM_CLAUDE_PROJECTS`.

## Rules

- Zero dependencies; Node built-ins and `node:sqlite` only.
- No code comments.
- A test for every rule.
- Hooks use shell built-ins and always exit 0.
- Output goes to stderr; a command's stdout stays untouched.
- No prompt, code, command or path text stored, except subagent text in `subwork.mjs`.
