#!/bin/sh
set -eu
[ $# -eq 2 ] || { echo "usage: packaging/package.sh <version> <dir with bin/headroom and Headroom.app>" >&2; exit 2; }
version=$1
src=$(cd "$2" && pwd -P)
root=$(cd "$(dirname "$0")/.." && pwd -P)
[ -x "$src/bin/headroom" ] && [ -d "$src/Headroom.app" ] || { echo "missing bin/headroom or Headroom.app in $src" >&2; exit 1; }
out=$root/dist
name=headroom-$version
rm -rf "$out/$name" "$out/$name-macos.tar.gz" "$out/$name-macos.tar.gz.sha256"
mkdir -p "$out/$name/bin"
cp "$src/bin/headroom" "$out/$name/bin/headroom"
chmod 755 "$out/$name/bin/headroom"
ditto "$src/Headroom.app" "$out/$name/Headroom.app"
cp -R "$root/hooks" "$out/$name/hooks"
cp "$root/LICENSE" "$root/README.md" "$out/$name/"
COPYFILE_DISABLE=1 tar -czf "$out/$name-macos.tar.gz" -C "$out" "$name"
(cd "$out" && shasum -a 256 "$name-macos.tar.gz" > "$name-macos.tar.gz.sha256")
rm -rf "$out/$name"
cat "$out/$name-macos.tar.gz.sha256"
