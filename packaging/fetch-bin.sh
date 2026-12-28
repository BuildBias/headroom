#!/bin/sh
set -eu
[ -z "${HEADROOM_NO_FETCH:-}" ] || exit 0
root=$(cd "$(dirname "$0")/.." && pwd -P)
if [ -d "$HOME/Applications/Headroom.app" ] || [ -d /Applications/Headroom.app ]; then : > "$root/.app-fetched"; fi
[ -x "$root/bin/headroom" ] && [ -e "$root/.app-fetched" ] && exit 0
version=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$root/.claude-plugin/plugin.json" | head -1)
[ -n "$version" ] || exit 1
url=${HEADROOM_DOWNLOAD:-https://github.com/BuildBias/headroom/releases/download}/v$version/headroom-$version-macos.tar.gz
lock=$root/.fetch-lock
mkdir "$lock" 2>/dev/null || {
  [ -n "$(find "$lock" -maxdepth 0 -mmin +5 2>/dev/null)" ] || exit 0
  rm -rf "$lock"
  mkdir "$lock"
}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/headroom.XXXXXX")
trap 'rm -rf "$tmp" "$lock"' EXIT INT TERM
curl -fsSL --max-time 120 "$url" -o "$tmp/release.tar.gz"
curl -fsSL --max-time 30 "$url.sha256" -o "$tmp/sum"
want=$(awk '{print $1; exit}' "$tmp/sum")
got=$(shasum -a 256 "$tmp/release.tar.gz" | awk '{print $1}')
[ -n "$want" ] && [ "$want" = "$got" ] || exit 1
tar -xzf "$tmp/release.tar.gz" -C "$tmp"
"$tmp/headroom-$version/bin/headroom" place "$tmp/headroom-$version" --plugin "$root"
