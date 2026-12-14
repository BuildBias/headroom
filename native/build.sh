#!/bin/sh
set -e
cd "$(dirname "$0")"
sh view-page.sh
swift build -c release --arch arm64 --arch x86_64 "$@"
mkdir -p build ../bin
cp "$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path "$@")/headroom" build/headroom
strip build/headroom 2>/dev/null
codesign --force -s - build/headroom
cp build/headroom ../bin/headroom.new
mv ../bin/headroom.new ../bin/headroom
lipo -info build/headroom
size=$(wc -c < build/headroom)
echo "headroom $((size / 1024)) KB: $(cd .. && pwd -P)/bin/headroom, $(pwd -P)/build/headroom"
