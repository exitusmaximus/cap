#!/bin/sh
set -e
cd "$(dirname "$0")"
APP=Cap
SIGN=${SIGN:--}   # "-" = ad-hoc; or: SIGN="Developer ID Application: NAME (TEAMID)" sh build.sh
SRC=${1:-capapp.swift}
echo "building $SRC"

rm -rf build "$APP.app"
mkdir -p build "$APP.app/Contents/MacOS"

swiftc -O -target arm64-apple-macos14.0  "$SRC" -o build/cap-arm64
swiftc -O -target x86_64-apple-macos14.0 "$SRC" -o build/cap-x86_64
lipo -create build/cap-arm64 build/cap-x86_64 -output "$APP.app/Contents/MacOS/cap"
strip -x "$APP.app/Contents/MacOS/cap"
lipo -archs "$APP.app/Contents/MacOS/cap"

cp Info.plist "$APP.app/Contents/"
codesign -s "$SIGN" --force --timestamp=none --options runtime --entitlements ent.plist "$APP.app"
codesign --verify --strict --deep -vv "$APP.app"

rm -rf dmg_stage "$APP.dmg"
mkdir dmg_stage
cp -R "$APP.app" dmg_stage/
ln -s /Applications dmg_stage/Applications
hdiutil create -volname "$APP" -srcfolder dmg_stage -ov -format UDZO "$APP.dmg"
rm -rf dmg_stage
