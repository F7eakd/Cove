#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build/checks
javac --release 17 -d build/checks src/main/java/local/cove/network/Profiles.java checks/*.java
java -cp build/checks local.cove.network.Checks
java -cp build/checks Syntax src/main/java/local/cove/network/*.java
