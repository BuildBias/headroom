#!/bin/sh
set -eu
[ -z "${HEADROOM_NO_FETCH:-}" ] || exit 0
root=$(cd "$(dirname "$0")/.." && pwd -P)
apps=$HOME/Applications
need_app=
if [ -d "$apps/Headroom.app" ] || [ -d /Applications/Headroom.app ]; then
  : > "$root/.app-fetched"
elif [ ! -e "$root/.app-fetched" ]; then
  need_app=1
fi
[ -x "$root/bin/headroom" ] && [ -z "$need_app" ] && exit 0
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
tar -xzf "$tmp/$name" -C "$tmp"
if [ ! -x "$root/bin/headroom" ]; then
  mkdir -p "$root/bin"
  mv "$tmp/headroom-$version/bin/headroom" "$root/bin/headroom.new"
  chmod 755 "$root/bin/headroom.new"
  mv "$root/bin/headroom.new" "$root/bin/headroom"
fi
[ -z "$need_app" ] || : > "$root/.app-fetched"
if [ -n "$need_app" ] && [ -d "$tmp/headroom-$version/Headroom.app" ]; then
  mkdir -p "$apps"
  rm -rf "$apps/Headroom.app.new"
  ditto "$tmp/headroom-$version/Headroom.app" "$apps/Headroom.app.new"
  mv "$apps/Headroom.app.new" "$apps/Headroom.app"
  [ -n "${HEADROOM_NO_OPEN:-}" ] || open "$apps/Headroom.app" || true
fi
