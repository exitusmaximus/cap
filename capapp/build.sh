#!/bin/sh
set -e
cd "$(dirname "$0")"
APP=Cap
SRC=${1:-$(ls capapp_[0-9]*.swift 2>/dev/null | sort | tail -n1)}
SRC=${SRC:-capapp.swift}
echo "building $SRC"
rm -rf "$APP.app"
mkdir -p "$APP.app/Contents/MacOS"
swiftc -O "$SRC" -o "$APP.app/Contents/MacOS/cap"
cp Info.plist "$APP.app/Contents/"
codesign -s - --force "$APP.app"
