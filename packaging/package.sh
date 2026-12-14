#!/bin/sh
set -eu
[ $# -eq 2 ] || { echo "usage: packaging/package.sh <version> <binary>" >&2; exit 2; }
version=$1
binary=$2
root=$(cd "$(dirname "$0")/.." && pwd -P)
out=$root/dist
name=headroom-$version
rm -rf "$out/$name" "$out/$name-macos.tar.gz" "$out/$name-macos.tar.gz.sha256"
mkdir -p "$out/$name/bin"
cp "$binary" "$out/$name/bin/headroom"
chmod 755 "$out/$name/bin/headroom"
cp -R "$root/hooks" "$out/$name/hooks"
cp "$root/LICENSE" "$root/README.md" "$out/$name/"
COPYFILE_DISABLE=1 tar -czf "$out/$name-macos.tar.gz" -C "$out" "$name"
(cd "$out" && shasum -a 256 "$name-macos.tar.gz" > "$name-macos.tar.gz.sha256")
rm -rf "$out/$name"
cat "$out/$name-macos.tar.gz.sha256"
