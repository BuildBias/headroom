#!/bin/sh
set -eu
[ $# -eq 1 ] || { echo "usage: packaging/homebrew/update.sh <version>" >&2; exit 2; }
version=${1#v}
dir=$(cd "$(dirname "$0")" && pwd -P)
formula=$(cd "$dir/../.." && pwd -P)/Formula/headroom.rb
base=${HEADROOM_DOWNLOAD:-https://github.com/BuildBias/headroom/releases/download}
url=$base/v$version/headroom-$version-macos.tar.gz
sum=$(curl -fsSL "$url.sha256" | awk '{print $1; exit}')
case $sum in
  ????????????????????????????????????????????????????????????????) ;;
  *) echo "no sha256 at $url.sha256" >&2; exit 1 ;;
esac
sed -i '' \
  -e "s|^  url \".*\"|  url \"https://github.com/BuildBias/headroom/releases/download/v$version/headroom-$version-macos.tar.gz\"|" \
  -e "s|^  sha256 \".*\"|  sha256 \"$sum\"|" \
  "$formula"
grep -E '^  (url|sha256) ' "$formula"
