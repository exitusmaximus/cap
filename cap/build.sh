#!/bin/sh
set -e
cd "$(dirname "$0")"
SRC=${1:-cap.swift}
echo "building $SRC"

rm -rf build cap
mkdir -p build

swiftc -O -target arm64-apple-macos14.0  "$SRC" -o build/cap-arm64
swiftc -O -target x86_64-apple-macos14.0 "$SRC" -o build/cap-x86_64
lipo -create build/cap-arm64 build/cap-x86_64 -output cap
strip -x cap
lipo -archs cap
