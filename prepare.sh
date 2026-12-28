#!/bin/bash
set -eu
cd "$(dirname "$0")"
res=build/Cove.app/Contents/Resources
mkdir -p "$res" build/Cove.app/Contents/MacOS
mkdir -p build/upstream "$res/Licenses"
(
  cd build/upstream
  fetch() {
    if [ ! -f "$2" ]; then
      curl -fSL --retry 3 "https://github.com/$1/$2" -o "$2.part"
      mv "$2.part" "$2"
    fi
  }
  fetch XTLS/Xray-core/releases/download/v26.10.31 Xray-macos-arm64-v8a.zip
  fetch SagerNet/sing-box/releases/download/v1.12.12 sing-box-1.12.12-darwin-arm64.tar.gz
  fetch v2fly/geoip/releases/download/202612050636 geoip.dat
  fetch v2fly/domain-list-community/releases/download/20261225104325 dlc.dat
  shasum -a 256 -c ../../Release/Upstream.sha256
)
cp Release/Licenses/* Release/Components.txt "$res/Licenses/"
unzip -p build/upstream/Xray-macos-arm64-v8a.zip LICENSE > "$res/Licenses/Xray.txt"
unzip -p build/upstream/Xray-macos-arm64-v8a.zip xray > "$res/cove-xray"
sing=sing-box-1.12.12-darwin-arm64
tar -xOf "build/upstream/$sing.tar.gz" "$sing/LICENSE" > "$res/Licenses/sing-box.txt"
tar -xOf "build/upstream/$sing.tar.gz" "$sing/sing-box" > "$res/cove-node"
chmod 755 "$res/cove-node" "$res/cove-xray"
for engine in cove-node cove-xray; do
  codesign --verify --strict "$res/$engine" || codesign --force -s - "$res/$engine"
done
cp "$res/cove-node" "$res/router"
cp build/upstream/geoip.dat "$res/"
cp build/upstream/dlc.dat "$res/geosite.dat"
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
