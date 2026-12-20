#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ $(uname -sm) == 'Darwin arm64' ]] || { echo "Requires Apple silicon macOS"; exit 1; }
tools="$HOME/Library/Caches/CoveAndroid"
mkdir -p "$tools"
export JAVA_HOME="$tools/jdk/Contents/Home"
export ANDROID_HOME="$tools/sdk"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/27.2.12479018"
export PATH="$JAVA_HOME/bin:$tools/go/bin:$tools/gradle-8.11.1/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH"

fetch() {
    curl --proto '=https' --proto-redir '=https' -fL --connect-timeout 15 --retry 2 "$1" -o "$2.part"
    mv "$2.part" "$2"
}
verify() {
    echo "$1  $2" | shasum -a "$3" -c -
}
(
    cd "$tools"
    if [[ ! -x "$JAVA_HOME/bin/javac" ]]; then
        fetch 'https://api.adoptium.net/v3/assets/latest/17/hotspot?architecture=aarch64&image_type=jdk&os=mac&vendor=eclipse' jdk.json
        url=$(python3 -c 'import json; print(json.load(open("jdk.json"))[0]["binary"]["package"]["link"])')
        hash=$(python3 -c 'import json; print(json.load(open("jdk.json"))[0]["binary"]["package"]["checksum"])')
        fetch "$url" jdk.tar.gz
        verify "$hash" jdk.tar.gz 256
        mkdir -p jdk
        tar -xzf jdk.tar.gz --strip-components=1 -C jdk
    fi
    if [[ ! -x go/bin/go ]]; then
        fetch https://go.dev/dl/go1.23.12.darwin-arm64.tar.gz go.tar.gz
        verify 5bfa117e401ae64e7ffb960243c448b535fe007e682a13ff6c7371f4a6f0ccaa go.tar.gz 256
        tar -xzf go.tar.gz
    fi
    if [[ ! -x gradle-8.11.1/bin/gradle ]]; then
        fetch https://services.gradle.org/distributions/gradle-8.11.1-bin.zip gradle.zip
        verify f397b287023acdba1e9f6fc5ea72d22dd63669d59ed4a289a29b1a76eee151c6 gradle.zip 256
        unzip -oq gradle.zip
    fi
    if [[ ! -x sdk/cmdline-tools/latest/bin/sdkmanager ]]; then
        fetch https://dl.google.com/android/repository/repository2-1.xml repository.xml
        python3 - <<'PY' > sdk-download
import xml.etree.ElementTree as ET
root=ET.parse("repository.xml")
for element in root.iter():
    element.tag=element.tag.split("}")[-1]
archives=root.findall(".//remotePackage[@path='cmdline-tools;13.0']/archives/archive")
for archive in archives:
    if archive.findtext("host-os")=="macosx":
        print(archive.findtext("complete/url"), archive.findtext("complete/checksum"))
        break
else:
    raise SystemExit("Google SDK command line tools 13.0 unavailable")
PY
        read -r filename hash < sdk-download
        fetch "https://dl.google.com/android/repository/$filename" tools.zip
        case ${#hash} in
            40) verify "$hash" tools.zip 1;;
            64) verify "$hash" tools.zip 256;;
            *) echo "Unexpected SDK checksum"; exit 1;;
        esac
        mkdir -p sdk/cmdline-tools
        unzip -oq tools.zip
        mv cmdline-tools sdk/cmdline-tools/latest
    fi
)
./check.sh
sdkmanager --sdk_root="$ANDROID_HOME" 'platform-tools' 'platforms;android-35' 'build-tools;35.0.0' 'ndk;27.2.12479018'
./build.sh
apk=(build/outputs/apk/debug/*.apk)
"$ANDROID_HOME/build-tools/35.0.0/apksigner" verify --verbose "${apk[0]}"
cp "${apk[0]}" Cove-debug.apk
echo "Verified APK: $PWD/Cove-debug.apk"
