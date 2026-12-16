#!/bin/sh
set -eu
[ $# -eq 1 ] || { echo "usage: packaging/release.sh <version>" >&2; exit 2; }
version=${1#v}
root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root"
step() { printf '\n== %s\n' "$*"; }
die() { printf 'release: %s\n' "$*" >&2; exit 1; }

step "check"
[ -z "${HEADROOM_ADHOC:-}" ] || die "HEADROOM_ADHOC is set; releases are signed with the Developer ID"
[ -z "$(git status --porcelain)" ] || { git status --short >&2; die "working tree not clean"; }
plugin=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' .claude-plugin/plugin.json | head -1)
[ "$plugin" = "$version" ] || die "plugin.json version $plugin, expected $version"
! git rev-parse -q --verify "refs/tags/v$version" >/dev/null || die "tag v$version exists"
echo "version $version, $(git rev-parse --abbrev-ref HEAD) at $(git rev-parse --short HEAD)"

step "swift test"
plan=$(cd native && headroom plan --json -- swift test 2>/dev/null) || plan='{}'
bound=$(PLAN=$plan node --input-type=module -e "
import { loadLimits } from '$root/lib/limits.mjs'
const q = loadLimits().queue, e = JSON.parse(process.env.PLAN).estimate ?? {}
const longest = e.maxS ?? (e.minutes ?? 10) * 60
console.log(Math.ceil(Math.max(q.overdueMinSeconds, q.overdueFactor * longest)))
") || die "could not work out the swift test time limit"
basis=$(printf '%s' "$plan" | sed -n 's/.*"basis":"\([^"]*\)".*/\1/p')
echo "time limit ${bound}s: Headroom's overdue rule on the longest recorded swift test (${basis:-no runs recorded, type guess})"
set -m
(cd native && exec swift test) &
tp=$!
set +m
waited=0
while kill -0 "$tp" 2>/dev/null; do
  if [ "$waited" -ge "$bound" ]; then
    kill -TERM -"$tp" 2>/dev/null || true
    sleep 5
    kill -KILL -"$tp" 2>/dev/null || true
    die "swift test still running after ${bound}s; stopped it"
  fi
  sleep 5
  waited=$((waited + 5))
done
wait "$tp" || die "swift test failed"

step "build"
sh native/build.sh
HEADROOM_CLI=$root/native/build/headroom sh app/build.sh

step "sign"
stage=$root/dist/stage
rm -rf "$stage"
mkdir -p "$stage/bin"
cp native/build/headroom "$stage/bin/headroom"
ditto app/build/Headroom.app "$stage/Headroom.app"
sh packaging/sign.sh "$stage"

step "notarize"
sh packaging/notarize.sh "$stage/Headroom.app"
cli_zip=$root/dist/headroom-$version-cli.zip
rm -f "$cli_zip"
ditto -c -k "$stage/bin/headroom" "$cli_zip"
sh packaging/notarize.sh "$cli_zip"
rm -f "$cli_zip"

step "package"
sh packaging/package.sh "$version" "$stage"
rm -rf "$stage"

tar=dist/headroom-$version-macos.tar.gz
cat <<EOF

== remaining steps
git tag v$version && git push origin HEAD v$version
gh release create v$version $tar $tar.sha256 --title "Headroom $version" --generate-notes
sh packaging/homebrew/update.sh $version
git commit -m "Homebrew cask for $version" Casks/headroom.rb && git push origin HEAD
EOF
