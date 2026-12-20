#!/bin/bash
set -eu
cd "$(dirname "$0")"
bash prepare.sh
python3 Geo.py
app=build/Cove.app
mkdir -p build/Cove.iconset
clang -Os Icon.c -framework CoreGraphics -framework ImageIO -framework CoreFoundation -o build/icon
build/icon
python3 PackIcon.py
cp Info.plist "$app/Contents/"
swiftc -O -whole-module-optimization -target arm64-apple-macos14.0 Sources/*.swift build/Digests.swift -o "$app/Contents/MacOS/Cove"
codesign --force --options runtime --sign "${COVE_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
