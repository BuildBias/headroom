# Set up Headroom

For the coding agent doing the setup. Run each step, check it, stop and tell the user if a check fails.
Shell variables may not last between your commands: repeat the `H=` line, or use the full path.

## 1. Check

```sh
uname -sm
node -v
```

- `Darwin arm64` or `Darwin x86_64`; anything else: stop, Headroom is macOS only.
- Node `v24` or newer; older: stop, ask the user to install Node 24+.
- You are Claude Code: do step 2. You are Codex: do step 3. Both on this Mac: do both.

## 2. Claude Code

```sh
grep -n 'hooks/pretool.sh' ~/.claude/settings.json
```

- A hit outside a plugin: Headroom hooks are already in settings; show the user, ask before removing them.

```sh
claude plugin marketplace add BuildBias/headroom
claude plugin install headroom@headroom
H=$(ls -d ~/.claude/plugins/cache/headroom/headroom/*/ | tail -1)headroom.mjs
ls "$H"
```

- Check: `claude plugin list` shows `headroom@headroom` enabled.
- Tell the user: start a new session; hooks load at session start.

## 3. Codex

```sh
if [ -d ~/.headroom/headroom ]; then git -C ~/.headroom/headroom pull --ff-only; else git clone https://github.com/BuildBias/headroom.git ~/.headroom/headroom; fi
H=~/.headroom/headroom/headroom.mjs
mkdir -p ~/.codex
[ -f ~/.codex/hooks.json ] && cp ~/.codex/hooks.json ~/.codex/hooks.json.bak-headroom
node "$H" install --print codex --into ~/.codex/hooks.json > ~/.codex/hooks.json.new
diff ~/.codex/hooks.json ~/.codex/hooks.json.new
mv ~/.codex/hooks.json.new ~/.codex/hooks.json
```

- Show the user the diff before `mv`; existing hooks stay, Headroom's are added.
- Check: `grep -nE 'hooks *= *false|codex_hooks *= *false' ~/.codex/config.toml`; a hit: hooks are off, tell the user.
- Check: `grep -n headroom ~/.codex/config.toml`; a `[hooks]` entry there: show the user, it would run twice.
- Tell the user: start a new Codex session, open `/hooks`, trust the Headroom hooks.

## 4. Menu bar app (optional, ask first)

```sh
xcrun swiftc --version
sh "$(dirname "$H")/app/build.sh"
mv "$(dirname "$H")/app/build/Headroom.app" /Applications/
open /Applications/Headroom.app
```

- `swiftc` missing: `xcode-select --install`, or skip the app.
- The app finds Headroom in the plugin folder or `~/.headroom/headroom`; `HEADROOM_DIR` overrides.

## 5. Verify

```sh
node "$H" status
node "$H" plan -- npm test
```

- `status`: one line per resource, ends with `go`, `light` or `stop`.
- `plan`: type `test-suite`, an estimate, start now or wait.

## 6. Finish

Tell the user, one line each:

- Claude Code plugin `headroom@headroom`, or Codex hooks in `~/.codex/hooks.json` (backup `.bak-headroom`).
- Tool: the path in `$H`.
- Data and settings: `~/Library/Application Support/Headroom` (`headroom.config.json` goes here).
- Menu bar app: `/Applications/Headroom.app`, if built.
- Next: start a new session.

## Uninstall

```sh
claude plugin uninstall headroom@headroom
claude plugin marketplace remove headroom
node ~/.headroom/headroom/headroom.mjs install --print codex --into ~/.codex/hooks.json --remove > ~/.codex/hooks.json.new && mv ~/.codex/hooks.json.new ~/.codex/hooks.json
rm -rf ~/.headroom/headroom
rm -rf /Applications/Headroom.app
```

- Run only the lines for what was installed; quit the menu bar app first.
- Data: `~/Library/Application Support/Headroom`; ask the user before deleting it.
