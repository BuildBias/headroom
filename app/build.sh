#!/bin/sh
set -e
cd "$(dirname "$0")"
APP=build/Headroom.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -o "$APP/Contents/MacOS/Headroom" HeadroomBar.swift -framework AppKit -framework WebKit -framework ServiceManagement
cp Info.plist "$APP/Contents/Info.plist"
codesign --force -s - "$APP"
echo "$PWD/$APP"
