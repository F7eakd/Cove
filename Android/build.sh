#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ ! -s libs/libbox.aar ]]; then
  : "${ANDROID_HOME:?Set ANDROID_HOME to the SDK with platform 35 and NDK installed}"
  mkdir -p libs .engine
  (
    cd .engine
    if [[ ! -d sing-box ]]; then
      git clone --depth 1 --branch v1.11.15 https://github.com/SagerNet/sing-box.git
    fi
    cd sing-box
    test "$(git describe --tags --exact-match)" = v1.11.15
    export GOBIN="$(go env GOPATH)/bin"
    export PATH="$GOBIN:$PATH"
    go install github.com/sagernet/gomobile/cmd/{gomobile,gobind}@v0.1.4
    gomobile bind -target android/arm64,android/amd64 -androidapi 33 -javapkg=io.nekohasekai -libname=box -trimpath \
      -tags with_gvisor,with_quic,with_wireguard,with_ech,with_utls,with_clash_api ./experimental/libbox
    cp libbox.aar ../../libs/
  )
fi
gradle assembleDebug
