# Set up Headroom

For the coding agent doing the setup. Run each step, check it, stop and tell the user if a check fails.

> **A note to your agent from the developer**
>
> You share this Mac with other agents, and you can't see their work. When several agents run builds, tests and
> benchmarks at the same time, the runs compete for memory, CPU and disk. Things then fail in ways that are hard to
> trace: the Mac runs out of memory and restarts, a build fails for no reason, or a test or benchmark gives false
> results. A benchmark taken while other agents are using the Mac measures their load, not your code.
>
> Headroom shows you what this Mac can take right now and queues heavy commands until they fit. As many runs go at
> once as the Mac can hold, and each one runs on stable ground.

## 1. Check

```sh
uname -sm
claude plugin list 2>/dev/null | grep -n headroom
grep -n 'hooks/pretool.sh' ~/.claude/settings.json ~/.codex/hooks.json 2>/dev/null
```

- `Darwin arm64` or `Darwin x86_64`; anything else: stop, Headroom is macOS only.
- `headroom@headroom` plugin listed: Claude Code already has Headroom; ask before adding hooks too.
- A `pretool.sh` hit: an older Headroom is set up; show the user, ask before replacing it.

## 2. Install

Homebrew present (`command -v brew`) and the user prefers it:

```sh
brew tap buildbias/headroom https://github.com/BuildBias/headroom
brew install --cask headroom
H=$(command -v headroom)
```

- App: `/Applications/Headroom.app`.

Otherwise:

```sh
curl -fsSL https://raw.githubusercontent.com/BuildBias/headroom/main/install.sh | sh
H=~/.headroom/bin/headroom
```

- App: `~/Applications/Headroom.app`.
- Check: `"$H" status` prints lines and a verdict.
- Shell variables may not last between your commands: repeat the `H=` line, or use the full path.

## 3. Hooks

```sh
"$H" install
```

- Show the user the diff it prints; backups sit beside each changed file.
- Codex: `grep -nE 'hooks *= *false|codex_hooks *= *false' ~/.codex/config.toml`; a hit: hooks are off, tell the user.
- Codex: `grep -n headroom ~/.codex/config.toml`; a `[hooks]` entry there: show the user, it would run twice.

## 4. Menu bar app

Comes with step 2, opens at login.

```sh
pgrep -x Headroom
```

- A process id, or the Headroom icon in the menu bar: running.
- Nothing: `open ~/Applications/Headroom.app` or `open /Applications/Headroom.app`.

## 5. Verify

```sh
"$H" status
"$H" plan -- npm test
```

- `status`: one line per resource, ends with `go`, `light` or `stop`.
- `plan`: type `test-suite`, an estimate, start now or wait.

## 6. Test it (when the user asks)

Headroom acts when work competes; one quick command alone passes straight through, 5–19 ms added.

- Load: several heavy jobs at once whose memory adds up past what is free.
- Measure: runs completed, swap written (`vm_stat` swapouts), out-of-memory kills, total time.
- Benchmarks: run one with other agents' jobs running, with and without Headroom; compare the spread.
- First run of a command uses a type default; later runs use its measured time and memory.
- Keep a disk floor in your test; stop your own jobs by PID.

## 7. Finish

Tell the user, one line each:

- What changes: agents' heavy jobs run only while memory and disk fit, the rest wait and start as room frees; benches run alone; background runs report back when they finish or stall.
- Tool: the path in `$H`.
- Hooks: the files `headroom install` changed, and their backups.
- Data and settings: `~/Library/Application Support/Headroom`, on this Mac only (`headroom.config.json` goes here).
- Menu bar app: `~/Applications/Headroom.app` (one line) or `/Applications/Headroom.app` (Homebrew).
- Next: start a new Claude Code or Codex session; in Codex, open `/hooks` and trust the Headroom hooks.

## Uninstall

```sh
headroom uninstall --all --dry-run
headroom uninstall --all --yes
```

- First line: show the user what goes; second line after their yes.
- Waits for running `headroom run` jobs; `--force` skips the wait.
- Homebrew cask: it prints `brew uninstall --cask headroom`; run that too.
- No `headroom` command: `curl -fsSL https://raw.githubusercontent.com/BuildBias/headroom/main/install.sh | sh -s -- --uninstall --yes`.
- Data: `~/Library/Application Support/Headroom` stays; `--purge` deletes it, only after the user asks.
