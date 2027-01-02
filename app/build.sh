#!/bin/sh
set -eu
cd "$(dirname "$0")"
root=$(cd .. && pwd -P)
cli=${HEADROOM_CLI:-}
if [ -z "$cli" ]; then
  sh "$root/native/build.sh"
  cli=$root/native/build/headroom
fi
for arch in arm64 x86_64; do lipo "$cli" -verify_arch "$arch"; done
version=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$root/.claude-plugin/plugin.json" | head -1)
APP=build/Headroom.app
rm -rf "$APP" build/arch build/src
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources/bin" build/arch build/src
cp HeadroomBar.swift build/src/main.swift
core=$root/native/Sources/HeadroomCore
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos14.0" -o "build/arch/Headroom-$arch" build/src/main.swift Feed.swift Page.swift "$core/Update/Update.swift" "$core/OS/AppIcon.swift" \
    -framework AppKit -framework WebKit -framework ServiceManagement -framework Security -framework IOKit
done
rm -rf build/src
lipo -create -output "$APP/Contents/MacOS/Headroom" build/arch/Headroom-arm64 build/arch/Headroom-x86_64
rm -rf build/arch
cp Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$APP/Contents/Info.plist"
cp "$cli" "$APP/Contents/Helpers/headroom"
chmod 755 "$APP/Contents/Helpers/headroom"
cp -R "$root/hooks" "$APP/Contents/Resources/hooks"
cp "$root/lib/view.html" "$APP/Contents/Resources/view.html"
cp "$root/install.sh" "$APP/Contents/Resources/install.sh"
ln -s ../../Helpers/headroom "$APP/Contents/Resources/bin/headroom"
codesign --force -s - -i com.buildbias.headroom.cli "$APP/Contents/Helpers/headroom"
codesign --force -s - "$APP"
rm -rf build/bin build/hooks
mkdir -p build/bin
cp "$APP/Contents/Helpers/headroom" build/bin/headroom
cp -R "$root/hooks" build/hooks
lipo -info "$APP/Contents/MacOS/Headroom"
echo "$PWD/$APP"
