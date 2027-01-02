# Developing Headroom

## Folder map

- `native/`: the `headroom` binary in Swift; `native/PORT.md` maps each `lib/` file to its Swift file.
- `headroom.mjs`, `lib/`, `test/`: the Node version, kept as reference until the port is done, then removed.
- `hooks/*.sh`: doors: each finds the program and `exec`s `headroom hook <its own name>`. Names, paths and arguments stay as they are: Codex trusts a hook by its command text.
- `hooks/pretool.sh`: PreToolUse; without the program (or with `HEADROOM_NODE`) a keyword check, then `headroom.mjs hook`.
- `hooks/session-start.sh`: SessionStart; fetches a missing program; without it, says the same text itself.
- `hooks/event.sh`: PostToolUse, Subagent, Notification, SessionEnd. `hooks/tell.sh`: UserPromptSubmit, Stop.
- `hooks/hooks.json`: the Claude Code plugin's hooks; equals `hookConfig(PLUGIN_HOOKS)` in `lib/hook.mjs`.
- `.claude-plugin/`: `plugin.json` and `marketplace.json`; bump `version` there to ship a plugin update.
- `SETUP.md`: setup steps for a user's coding agent.
- `install.sh`: the one-line installer: downloads, checks the sum, then runs the release's own `install.sh --from <folder>`:
  `headroom place`, then `headroom install`. The app's update runs the same `--from`, also from older versions.
- `packaging/release.sh`: the whole release, up to the printed publish steps.
- `packaging/sign.sh`: Developer ID signing, hardened runtime, for `bin/headroom` and `Headroom.app`.
- `packaging/notarize.sh`: notarize a `.zip` or `.app`; staples the app.
- `packaging/package.sh`: release tarball (`bin/`, `hooks/`, `Headroom.app`) and `.sha256` into `dist/`.
- `packaging/fetch-bin.sh`: downloads the plugin's release, then `headroom place <folder> --plugin <plugin folder>`: the command into its `bin/`, the app into `~/Applications` once.
- `Casks/headroom.rb`: Homebrew cask, tapped from this repo; `packaging/homebrew/update.sh` fills version and sha256.
- `.github/workflows/ci.yml`: Swift and Node tests, script syntax.
- `.github/workflows/again.yml`: starts a run again, up to 5 times, when GitHub had no Mac free for it.
- Tests that wait give their helper its own thread, never `DispatchQueue.global()`: on a Mac with 3 cores, 3 waiting tests stop that queue.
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

1. Agent calls a shell command; `hooks/pretool.sh` hands the hook JSON to `headroom hook`.
2. No keyword from `HOOK_KEYWORDS`: exit 0, silent.
3. Keyword: it classifies (`types.mjs`); heavy or busy: deny with a `headroom run` line.
4. `headroom run` joins the queue of the keeper, which decides with `Admit.decide` and tells it to wait or start.
5. Runs the command without a shell, own `TMPDIR`, samples every 2 s.
6. The keeper records time, peaks, disk, leftovers in the ledger; the run prints at most 4 `headroom:` lines.
7. Next estimates (`estimate.mjs`) use the ledger.

Fail open: any Headroom error before start runs the command directly.

## Agent events

`headroom hook` answers every event by `hook_event_name`. Plain files in the state folder, no keeper needed; only a heavy command asks the keeper.

| File in `native/Sources/HeadroomCore/Run/` | Role |
| --- | --- |
| `Event.swift` | finds the fields of an event; large values are skipped, not built |
| `Record.swift` | a line in `now/` (commands) or `events/`; `sessions/` holds transcript and folder; trims `now/` and `events/` |
| `Hook.swift` | the answer before a command: `wakes` (keywords), then type, queue and room |
| `Start.swift` | the text for a new session: last verdict, notes, `tell/` lines |
| `Tell.swift` | mailboxes `tell/<session>[@<subagent>]`: a reader renames the file, a writer checks under `flock` that it still is the mailbox |
| `Wait.swift` | Stop: waits with kqueue while the session owns a job (`owned/`), exits 2 with the lines (`asyncRewake`); `tell/<session>.wait` holds the one waiter's pid |

- `headroom hook` without a door's name answers PreToolUse only and records nothing.
- Any error: silent, exit 0.

## The keeper

`headroom keep`: one process per state folder. It owns the queue, the running jobs, notes and hints, and it is the one that looks at the Mac.

| File in `native/Sources/HeadroomCore/Run/` | Role |
| --- | --- |
| `Keeper.swift` | the queue without clock, files or locks: `on(event, now)` gives effects; `Promises` holds an answer until its change is saved |
| `Book.swift` | `Book` saves changes in one transaction; `Sight` reads the Mac, estimates and older versions' jobs |
| `Watch.swift` | `Watchers`: who watches and when the next look is due; `Watch`: one look, what it remembers for the next, and the answers built from it |
| `Serve.swift` | the process: one kqueue loop, one thread each for storing, deciding and watching |
| `Wire.swift` | socket, messages (one JSON object per line), events |
| `Link.swift` | the client's end: finds or starts the keeper |

- The first client starts it under `keeper.turn`; `keeper.lock` holds its pid; the socket is `keeper.sock`, or in the user's temp folder when the path is too long.
- It leaves when its program or state folder is replaced or gone and nobody waits. Running jobs join the next one.
- It lifts itself out of background; started with a lower priority it cannot lift (`nice`, `taskpolicy -c`), it leaves one second after the last connection, or when only watchers are connected and one of them can start a better one.
- A row in `jobs` with `heartbeat` 0 belongs to the keeper: older versions see it as alive and leave it.
- `beat_gap` 0 on a running row: started by the keeper. Without it, an older version gave the place, and the keeper starts the job.
- Nothing is told before it is saved. A start is refused when older versions changed the queue since the look it is based on.
- SQLite in WAL with `synchronous = NORMAL`: a commit syncs only when it is the first after a checkpoint emptied the log. The keeper makes checkpoints itself, when nothing runs, and that first commit right after.
- `watch` (`panel` true or false) sends states until the connection closes: `icon` every `pollSeconds`, `panel` every 4 s, both within 0.25 s of a queue change. Nobody watching: no looks.
- A reader that does not keep up gets the newest state; older unsent ones are dropped.
- `look` is one question (`status`, `reading`, `board`, `room`, `holders`, `panel`, `app`, `subagent`). A sandbox without network builds the same answer itself with its own `Watch`.
- A look remembers: processes by pid and start (`Crowd.swift`), energy and network samples (`Scan.swift`), session files by size, time and inode, peaks, idle times. Tables get idle times, peaks and history every `historyEverySeconds`.
- `watch`, `look` and `hello` carry `v` 2: a keeper of 0.3.23 or older leaves. Who asked then starts the new one under `keeper.turn`, so waiting older commands cannot start an old one first. All other messages stay `v` 1.
- Everything that shows a decision stays `JSON`, as in `Admit`; the keeper's events, effects and changes are typed.
- `HEADROOM_WALKS=1500 swift test --filter KeeperTests`: 12,000 random queues.

## Servers

A job or command that listens on a TCP port and does not end is a server: own group in the panel, `server :8080, up 13h` on `headroom board`, slot freed, never stalled or overdue.

- Read by `Native.ports` in our own process; about 1.4 ms for all 500 processes of a Mac, no `lsof`.
- `Logic/Servers.swift`: a type from `SEED` ends, and so does an exact command with a good finish (done, exit 0) that was never quiet for `stallSeconds`; they stay tasks, the command until it is overdue. A server stopped politely also exits 0, but was quiet.
- All others: a server once they listen and were quiet for `stallSeconds`; from then on also when busy, until nothing listens. The same exact command is one at once the next time (`commands.server`), whatever it finished before.
- `Servers.isKnown` answers both for a command: yes, no or unknown; the keeper sends it with the start, its look asks it for runs of older versions.
- A job: `headroom run` looks at its own tree and writes the ports to `jobs.ports`; for runs of older versions the keeper's look does it. Its ledger row has `server` 1 and teaches no time.
- An agent's own command: `Idle.Memory` adds up the CPU of each process with all below it; `calm` is kept in the table `idle`.
- Detached (`Crowd.detached`): at once, when its responsible process is an agent, or, for agents in a terminal, when its environment holds the session's id. It is read and compared, never kept.
- `headroom.servers` in the panel's state lists all three; jobs also stay in `headroom.running` with `standing` `server`, for older readers.

## Placing files

`Commands/Place.swift` is the only code that places files: `~/.headroom/{bin,hooks,LICENSE,README.md}`, `~/Applications/Headroom.app`, the link `~/.local/bin/headroom`.

- Order: check the release is whole, copy every changed part beside its target (`.new-<pid>`), start the new program once, quit the app, swap each part with `renamex_np(RENAME_SWAP)`, remove the old. The command goes first: it understands older hooks, not the other way round.
- macOS checks a program at its first start; moved or removed meanwhile, that start is killed or hangs. So the copy starts once before the swap, and the old one stays as long as that start took.
- Stopped at any moment, every part is there, old or new; the next run removes `.new*` and `.old*` and starts again.
- A part that is already the same is left alone, so a second run changes nothing.
- One at a time: `flock` on the home folder.
- `HEADROOM_NO_OPEN` neither quits nor opens the app.
- `bin/headroom` and the app's `Contents/Helpers/headroom` are one file, signed once and hard-linked in the tarball; copies are APFS clones.

## Adding a job type

1. Add it to `SEED` in `lib/types.mjs`: `heavy`, `memMB`, `cpu`, `minutes`, `diskMB`, `match`.
2. Add example commands to `SEED_CASES` in `test/cases.mjs`.
3. Command lacks every `HOOK_KEYWORDS` entry: add a keyword to `Hook.swift`, `lib/hook.mjs` and the `case` in `hooks/pretool.sh`.
4. Icon: `TYPE_ICON` in `lib/view.html`, `typeSymbol` in `app/HeadroomBar.swift`.

Personal types belong in `headroom.config.json` (gitignored), same fields.

## Changing limits

- Defaults: `defaults` in `lib/limits.mjs` (`stop`, `light`, `queue`, `hold`).
- Overrides: `headroom.config.json`, merged per section by `mergeLimits`.
- Config file: `HEADROOM_CONFIG`, else the state folder, else beside `headroom.mjs`; the first found wins.
- Limits follow measurements: change a number with the run data that shows why.

## Menu bar app

- `sh app/build.sh` builds `app/build/Headroom.app`: arm64 + x86_64, ad-hoc signed; `HEADROOM_CLI` skips the CLI build.
- `app/build` also gets `bin` and `hooks`, so `sh install.sh --from app/build` installs it.
- Bundle: `Contents/Helpers/headroom`, `Contents/Resources/hooks`, `Contents/Resources/bin/headroom` (link).
- Finds the CLI: bundled, `~/.headroom/bin/headroom`, then `PATH`.
- First launch turns on Open at Login once; the menu toggle keeps working.
- Finds the config beside the tool: `HEADROOM_DIR`, up from the app, newest Claude plugin cache, `~/.headroom/headroom`.
- `Feed.swift`: runs `headroom keep --address` (makes sure a keeper runs, prints its socket), connects and watches; waits 1, 2, 4 … 60 s between attempts; three missed states mean not connected.
- `Page.swift`: serves `lib/view.html`, the last state and icons under `headroom://panel/`; a new state tells the page to draw (`headroomPush`). The page polls only in the browser.
- Servers are not in the icon; a job that is one keeps the Mac awake.
- An update starts at once: placing files disturbs no run.
- Watches as panel until the page has drawn once and while the panel is open, as icon otherwise.
- Open in Browser starts `headroom view --port 0`, which leaves after 15 minutes without a request.
- Battery hold menu writes `hold.batteryPercent` to the config file the CLI reads.
- Energy list: an app group shows while it uses something now: power of at least `SHOWN_W` (0.005 W: the smallest value the panel prints as non-zero, two decimals), %CPU (other users' processes), or memory ≥ `MEM_NOISE_MB` (`Apps.swift`, 20 MB: the largest sample-to-sample memory rise of a job at rest, measured 17–18 Dec).
- Uninstall Headroom…: bundled `headroom uninstall --all --yes`, then `--unregister`, Trash, quit.

## Build

```sh
cd native
swift build
sh build.sh
```

- `swift build`: debug binary at `native/.build/debug/headroom`.
- `sh build.sh`: universal binary (arm64 + x86_64) at `native/build/headroom`.
- Xcode with Swift 6; links system `libsqlite3` and IOKit, no packages.

## Tests

```sh
cd native && swift test
node --test test/*.test.js
```

- Node tests of the hooks use the newest built `headroom`, or `HEADROOM_BIN`.

- Swift tests compare text with the Node version: Node 24+ on `PATH`.

Test env: `HEADROOM_STATE`, `HEADROOM_FAKE_READING`, `HEADROOM_VM_DIR`, `HEADROOM_POLL_SECONDS`, `HEADROOM_TMP_ROOT`,
`HEADROOM_CLAUDE_PROJECTS`, `HEADROOM_NO_FETCH`, `HEADROOM_NO_OPEN` (installers leave the app closed), `HEADROOM_CLAUDE_BIN`,
`HEADROOM_APP_DIRS`, `HEADROOM_TRASH`, `HEADROOM_BREW_PREFIXES`, `HEADROOM_UNINSTALL_POLL` (uninstall).

## Release

CI cannot sign, so releases are built on a Mac with the Developer ID in the keychain.

1. Bump `version` in `.claude-plugin/plugin.json`; commit to `main`.
2. `sh packaging/release.sh <version>`: tests, build, sign, notarize, staple, package.
3. Run the steps it prints: tag and push, `gh release create`, cask update, commit and push.
4. Check: `install.sh` on a clean user, `brew upgrade --cask headroom`, a new plugin session.

- `packaging/fetch-bin.sh` on `main` needs a release that knows `headroom place`: push it together with that release.
- `HEADROOM_SIGN_ID`: signing identity; default: the first "Developer ID Application" in the keychain.
- `HEADROOM_NOTARY_PROFILE`: `notarytool` keychain profile.
- Local test builds: `HEADROOM_ADHOC=1 sh packaging/sign.sh <dir>`.

Plugin binary: `packaging/fetch-bin.sh` downloads it once per plugin version, sha256 checked; git holds no binaries.

## Rules

- Zero dependencies: Swift with system libraries; Node built-ins only in the reference version.
- No code comments.
- A test for every rule.
- Hooks always exit 0, except the Stop waiter with lines: 2.
- Output goes to stderr; a command's stdout stays untouched.
- No prompt, code, command or path text stored, except subagent text in `subwork.mjs`.
