#!/bin/sh
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
[ -x "$root/bin/headroom" ] && exit 0
version=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$root/.claude-plugin/plugin.json" | head -1)
[ -n "$version" ] || exit 1
base=${HEADROOM_DOWNLOAD:-https://github.com/BuildBias/headroom/releases/download}
name=headroom-$version-macos.tar.gz
lock=$root/.fetch-lock
mkdir "$lock" 2>/dev/null || {
  [ -n "$(find "$lock" -maxdepth 0 -mmin +5 2>/dev/null)" ] || exit 0
  rm -rf "$lock"
  mkdir "$lock"
}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/headroom.XXXXXX")
trap 'rm -rf "$tmp" "$lock"' EXIT INT TERM
curl -fsSL --max-time 120 "$base/v$version/$name" -o "$tmp/$name"
curl -fsSL --max-time 30 "$base/v$version/$name.sha256" -o "$tmp/$name.sha256"
want=$(awk '{print $1; exit}' "$tmp/$name.sha256")
got=$(shasum -a 256 "$tmp/$name" | awk '{print $1}')
[ -n "$want" ] && [ "$want" = "$got" ] || exit 1
tar -xzf "$tmp/$name" -C "$tmp" "headroom-$version/bin/headroom"
mkdir -p "$root/bin"
mv "$tmp/headroom-$version/bin/headroom" "$root/bin/headroom.new"
chmod 755 "$root/bin/headroom.new"
mv "$root/bin/headroom.new" "$root/bin/headroom"
