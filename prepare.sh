#!/bin/bash
set -eu
cd "$(dirname "$0")"
res=build/Cove.app/Contents/Resources
mkdir -p "$res" build/Cove.app/Contents/MacOS
happ=/Applications/Happ.app/Contents
for pair in core/xray:cove-xray tun/sing-box:cove-node; do
  src="$happ/MacOS/${pair%:*}"
  target="$res/${pair#*:}"
  lipo "$src" -thin arm64 -output "$target"
  python3 verify.py "$target"
done
cp "$res/cove-node" "$res/router"
cp "$happ"/Resources/geo{ip,site}.dat "$res"
clang -Os -Wall -Werror Supervisor.c -o "$res/watch"
codesign --force -s - "$res/watch"
for name in router watch; do
  digest=$(shasum -a 256 "$res/$name" | cut -d' ' -f1)
  echo "let ${name}Digest = \"$digest\""
done > build/Digests.swift
swiftc -D COVE_HELPER -O -whole-module-optimization -target arm64-apple-macos14.0 Sources/{TunnelRequest,Profiles,Routing,Shield}.swift Helper/Daemon.swift -o "$res/CoveTunnel"
codesign --force -s - --options runtime --identifier local.cove.network.tunnel "$res/CoveTunnel"
codesign --verify --strict "$res/CoveTunnel"
echo "let helperDigest = \"$(shasum -a 256 "$res/CoveTunnel" | cut -d' ' -f1)\"" >>build/Digests.swift
echo "let helperCDHash = \"$(codesign -dv --verbose=4 "$res/CoveTunnel" 2>&1 | sed -n 's/^CDHash=//p')\"" >>build/Digests.swift
grep -Eq '^let helperCDHash = "[a-f0-9]{40}"$' build/Digests.swift
