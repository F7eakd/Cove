#!/bin/bash
set -eu
cd "$(dirname "$0")"
source Release/Target.sh
swiftc -target "$target" -D COVE_CHECKS Sources/{HealthProbe,Failover,TunnelRequest,TunnelClient,Library,Profiles,Language,Insights,Speed,InstalledApps,Shield,Routing,Engine}.swift build/Digests.swift Checks.swift -o build/Cove.app/Contents/MacOS/Checks
trap 'rm -f build/Cove.app/Contents/MacOS/Checks' EXIT
codesign --force -s - build/Cove.app/Contents/MacOS/Checks
build/Cove.app/Contents/MacOS/Checks
for file in build/firewall*.pf; do
    /sbin/pfctl -n -a com.apple/000.cove -f "$file"
done
/bin/sh -n build/firewall.sh
for file in build/helper-*.sh; do
    /bin/sh -n "$file"
done
plutil -lint build/helper-test.plist
codesign --verify --strict -R="cdhash H\"$(sed -n 's/^let helperCDHash = "\(.*\)"$/\1/p' build/Digests.swift)\"" build/Cove.app/Contents/Resources/CoveTunnel
set -eu
swiftc -target "$target" -D COVE_TEST -D COVE_HELPER Sources/{TunnelRequest,Profiles,Routing,Shield}.swift Helper/Daemon.swift Tests/XPC.swift -o build/TestIPC
codesign --force --options runtime -s - build/TestIPC
hash=$(codesign -dv --verbose=4 build/TestIPC 2>&1 | sed -n 's/^CDHash=//p')
build/TestIPC "$hash"
clienthash=$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:2' build/helper-test.plist)
codesign --verify --strict -R="cdhash H\"$clienthash\"" build/Cove.app/Contents/MacOS/Checks
