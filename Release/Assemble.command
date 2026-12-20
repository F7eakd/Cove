#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ -e Cove.app ]]; then echo 'Move the existing Cove.app out of this folder first.'; exit 1; fi
tmp=$(mktemp -d "$PWD/.assembly.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
app="$tmp/build/Cove.app"
mkdir -p "$tmp/build"
ditto payload "$app"
res="$app/Contents/Resources"
sourceApp="${1:-/Applications/Happ.app}"
if [[ ! -d "$sourceApp" && $# == 0 ]]; then sourceApp=/Applications/Cove.app; fi
if [[ -f "$sourceApp/Contents/Resources/cove-node" ]]; then
    cp "$sourceApp/Contents/Resources/"{cove-node,cove-xray} "$res/"
elif [[ -f "$sourceApp/Contents/MacOS/tun/sing-box" ]]; then
    lipo "$sourceApp/Contents/MacOS/tun/sing-box" -thin arm64 -output "$res/cove-node"
    lipo "$sourceApp/Contents/MacOS/core/xray" -thin arm64 -output "$res/cove-xray"
else
    echo 'A matching local copy of Happ or Cove is required. See README.txt.'
    exit 1
fi
cp "$sourceApp/Contents/Resources/"{geoip.dat,geosite.dat} "$res/"
manifest="$PWD/SHA256SUMS"
(cd "$res" && shasum -a 256 -c "$manifest") || { echo 'Incompatible engine or data version.'; exit 1; }
cp "$res/cove-node" "$res/router"
script="$PWD/Geo.py"
(cd "$tmp" && python3 "$script")
codesign --verify --strict "$app"
mv "$app" ./Cove.app
echo 'Cove.app is ready in this folder.'
