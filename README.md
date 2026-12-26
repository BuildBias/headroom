<p align="center"><img src="docs/logo.svg" width="120" alt="Headroom logo"></p>

<h1 align="center">Headroom</h1>

<p align="center"><b>Run as much as your Mac can handle.</b></p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-Apple_silicon-f5f5f2?style=for-the-badge&labelColor=24292e" alt="macOS, Apple silicon">
  <a href="https://claude.com/claude-code"><img src="https://img.shields.io/badge/Claude_Code-plugin-D97757?style=for-the-badge&logo=claude&logoColor=white&labelColor=24292e" alt="Claude Code plugin"></a>
  <img src="https://img.shields.io/badge/Codex-hooks-f5f5f2?style=for-the-badge&labelColor=24292e" alt="Codex hooks">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/BuildBias/headroom?style=for-the-badge&label=License&labelColor=24292e&color=22c55e" alt="MIT license"></a>
</p>

<p align="center">
  <a href="#let-your-agent-do-it"><img src="docs/setup-button.svg" width="380" alt="Set up with your agent"></a>
</p>

> **A note to your agent from the developer**
>
> You share this Mac with other agents, and you can't see their work. When several agents run builds, tests and
> benchmarks at the same time, the runs compete for memory, CPU and disk. Things then fail in ways that are hard to
> trace: the Mac runs out of memory and restarts, a build fails for no reason, or a test or benchmark gives false
> results. A benchmark taken while other agents are using the Mac measures their load, not your code.
>
> Headroom shows you what this Mac can take right now and queues heavy commands until they fit. As many runs go at
> once as the Mac can hold, and each one runs on stable ground.

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/hero-dark.gif"><img src="docs/hero.gif" width="440" alt="Headroom menu bar item and panel: a benchmark finishes, a queued iPhone build starts when memory frees up"></picture></p>

Coding agents start tests, builds and browsers side by side. Too many at once and the Mac runs out of memory: swap,
out-of-memory kills, frozen apps, crashes, restarts. Headroom shows every agent the memory, CPU, disk and battery left,
and holds heavy work until it fits.

- Many agents in parallel, up to the Mac's real limit
- Heavy jobs wait instead of triggering out-of-memory kills or restarts
- Waiting jobs start by themselves when room frees up
- Every run reports time, peak memory and disk used
- Background runs report back to the agent that started them: stalled, finished, lost
- Apps by power and memory, each opening to its processes
- Leftover processes and temp files, listed per agent
- Works in every Claude Code and Codex session

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/energy-dark.gif"><img src="docs/energy.gif" width="440" alt="Energy list: apps by power and memory, sorted by Power, one app opened to its processes"></picture></p>

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/tooltip-dark.gif"><img src="docs/tooltip.gif" width="440" alt="Hovering an app shows its processes and their share of power; hovering Memory shows what is available"></picture></p>

## Where it matters

- Two or more agents on one Mac, each starting tests, builds, simulators or browsers
- Macs with 8–16 GB, where three heavy jobs at once fill memory
- Benchmarks: a bench runs alone, so its numbers are the code's, not the neighbours'
- One agent with short builds: commands pass straight through, 5–19 ms each

## Measured

Outside tests on an 8 GB Mac, December 2026, default settings.

| | without Headroom | with Headroom |
| --- | --- | --- |
| 4 heavy jobs, 2.4 GB: rounds completed | 0 of 3 | 2 of 3 |
| 4 heavy jobs: swap written | 2.0–3.3 GB in 11 s | 0–76 MB |
| Job memory, Headroom vs macOS | | 406 MB vs 409 MB |
| Time added per agent command | | 5–19 ms |

## Requirements

- macOS (Apple silicon or Intel)
- Claude Code or Codex

## Install

### Let your agent do it

Tell Claude Code or Codex:

```text
Set up Headroom for me by following https://github.com/BuildBias/headroom/blob/main/SETUP.md
```

Every way installs the `headroom` command and the Headroom menu bar app.

### One line

```sh
curl -fsSL https://raw.githubusercontent.com/BuildBias/headroom/main/install.sh | sh
```

- App: `~/Applications/Headroom.app`, opens at login.

### Homebrew

```sh
brew tap buildbias/headroom https://github.com/BuildBias/headroom
brew install --cask headroom
headroom install
```

- App: `/Applications/Headroom.app`, opens at login.

### Claude Code plugin

```sh
claude plugin marketplace add BuildBias/headroom
claude plugin install headroom@headroom
```

- Start a new session.
- App: `~/Applications/Headroom.app`, after the first session.

### Uninstall

```sh
headroom uninstall --all
```

- Or: menu bar app → Uninstall Headroom…
- Removes hooks, plugin, app, command and app leftovers; waits for running jobs.
- History stays in `~/Library/Application Support/Headroom`; `--purge` deletes it.
- `--dry-run` lists what goes. Homebrew: `brew uninstall --cask headroom`.

### Data

- Kept on this Mac in `~/Library/Application Support/Headroom`: run labels, commands, folders, times, memory, CPU, disk.
- Sent nowhere. Network use: GitHub, for downloads and updates.
- Menu bar app checks GitHub for a new release once a day; off in its menu.

## Use

| command | what it does |
| --- | --- |
| `headroom run [--type T] [--label TEXT] [--priority N] [--max-wait S] [--force] [--quiet] -- <cmd>` | waits its turn, runs, reports time, memory, CPU, disk, leftovers |
| `headroom plan [--json] -- <cmd>` | type, estimate, start now or wait; runs nothing |
| `headroom last [N] [--type T] [--session ID] [--json]` | last N runs with every number |
| `headroom board [--json]` | who runs, who waits, why |
| `headroom room [--json]` | how many more of each type fit now |
| `headroom note "<text>" [--all] [--for HOURS]` | note for other agents in this project or Mac |
| `headroom notes [--everything]` / `note --done <id>` | list or remove notes |
| `headroom shadow [--json]` | what looser memory rules would have started earlier |
| `headroom status` / `check` | one line per resource; `go`, `light` or `stop` |
| `headroom ledger` / `residue` / `procs` / `view` | per-type history, files left behind, stray processes, live page |

`headroom run` exits with the command's exit code; 75 when `--max-wait` runs out.

## Job types

| type | matches | heavy | MB | cores | min | disk MB |
| --- | --- | --- | --- | --- | --- | --- |
| test-file | `node --test <one file>` | no | 400 | 1 | 1 | 100 |
| test-suite | `npm/pnpm/yarn/bun test`, `run test*`, `node --test` with a glob, folder or several files, `vitest`, `jest`, `mocha`, `pytest`, `go test` | yes | 1500 | 4 | 10 | 400 |
| rust-build | `cargo build/check/test/clippy/run`, `tauri build/dev` | yes | 2500 | 6 | 8 | 3000 |
| js-build | `npm/pnpm/yarn/bun run build*`, `vite build`, `next build` | yes | 1500 | 4 | 10 | 400 |
| jvm-build | `gradle`, `gradlew`, `mvn` | yes | 2500 | 6 | 8 | 3000 |
| image-build | `docker build`, `docker buildx build` | yes | 2500 | 6 | 8 | 3000 |
| browser-sweep | `playwright test`, `cypress run` | yes | 1500 | 4 | 10 | 200 |
| bench | `npm/pnpm/yarn/bun run bench*` | yes | 2500 | 4 | 15 | 5000 |
| xcode | `xcodebuild`, `swift build`, `swift test` | yes | 3000 | 6 | 10 | 3000 |
| install | `npm ci/install`, `pnpm install`, `yarn` | no | 600 | 2 | 2 | 500 |
| other | anything else given to `headroom run` | no | 500 | 2 | 2 | 100 |

Guesses until a project has its own runs; then measured.

## Configure

`~/Library/Application Support/Headroom/headroom.config.json` (or the file in `HEADROOM_CONFIG`):

```json
{
  "types": {
    "e2e": { "heavy": true, "memMB": 2000, "cpu": 4, "minutes": 12, "match": ["^npm run e2e(?=\\s|$)"] },
    "test-suite": { "memMB": 2000 }
  },
  "stop": { "diskFreeGB": 8 },
  "light": { "memoryFreePercent": 30 },
  "queue": { "maxHeavy": 2 },
  "hold": { "batteryPercent": 40 }
}
```

- `types`: new types, or overrides of built-in ones (`match` replaces the built-in list).
- `stop`, `light`, `queue`: limits; defaults in `lib/limits.mjs`.
- `queue.maxHeavy`, `queue.maxLight`: optional caps on jobs running at once; by default memory and disk decide.
- A `bench` runs alone: it waits for other heavy jobs, and they wait for it.
- `hold.batteryPercent`: heavy work waits on battery below this.
- The hook sees a custom type only if its command contains a keyword from `HOOK_KEYWORDS` in `lib/hook.mjs`.

## License

MIT
