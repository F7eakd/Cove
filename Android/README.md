# Cove for Android 13+

This is a source port of Cove 0.9 for API 33 and above. It uses the original icon, native Android views, Android Keystore and VpnService. The transport backend is [sing-box libbox v1.11.15](https://github.com/SagerNet/sing-box/tree/v1.11.15/experimental/libbox). The Mac helper, Apple executables, personal library and signing keys are excluded.

**Build status** — Android compilation, libbox integration and device traffic are unverified. Do not rely on this build for traffic protection. The host checks exercise Java parsing and configuration generation only.

## Build on this Apple silicon Mac

Open Build-Cove.command in Terminal. It downloads the toolchain to ~/Library/Caches/CoveAndroid, runs the host checks, requests any required SDK license decisions, builds and checks the APK signature. Successful runs put Cove-debug.apk beside this file. Network access is required. This launcher has only been syntax checked and tested through the first network request.

## Build a debug APK

Use this directory as the project root. Install OpenJDK 17, Gradle 8.11.1, Git, Go 1.23.12 and the Android SDK. Set JAVA_HOME and ANDROID_HOME and put the tools on PATH. The first build needs internet access.

```sh
sdkmanager 'platforms;android-35' 'build-tools;35.0.0' 'ndk;27.2.12479018'
export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/27.2.12479018"
./check.sh
./build.sh
adb install -r build/outputs/apk/debug/*.apk
```

The build script compiles libbox for arm64 phones and x86_64 emulators using SagerNet gomobile. It reuses libs/libbox.aar on subsequent builds. Remove the AAR before changing engine versions. The optional GitHub Actions workflow runs manually when this directory is the repository root. It uploads the debug APK as an artifact. No workflow has been run or source published. Review the [upstream license](https://github.com/SagerNet/sing-box/blob/v1.11.15/LICENSE) and dependency updates before distribution.

## Use

Tap **Add**. Paste links, select a UTF-8 file or check **Download HTTPS subscription** for a subscription URL. Without the checkbox, an HTTPS link denotes an HTTPS proxy. Subscription downloads use the regular network, accept HTTP 200 without redirects and are limited to 8 MiB. Refresh replaces the group after a successful parse. A partial import keeps the recognized entries. Re-import profiles on Android since Mac Keychain keys stay on the Mac.

Select a server, review **Routing**, then tap **Connect** and approve Android VPN access. A running service indicates local startup only. The notification can stop it. Switching restarts the session and can interrupt transfers. Local proxy mode opens an unauthenticated mixed listener on 127.0.0.1 port 18790, accessible to other apps. It does not route the whole device. Both modes request VPN authorization.

Supported link families include VLESS, VMess, Trojan, Shadowsocks without plugins, HTTP(S), SOCKS, Hysteria 2 and TUIC. Provider-specific options can fail. The importer skips explicit insecure TLS flags. Arbitrary outbound JSON, encrypted Happ links, WireGuard, AnyTLS, Hysteria 1 and Xray-specific transports are outside this version.

VPN mode requests IPv4 and IPv6 default routes. Cove excludes itself to avoid loops. Package exclusions and direct domain or LAN rules deliberately allow direct connections. DNS port 53 is sent to the engine with Cloudflare DoH via the exit. Endpoint bootstrap can use local DNS. Domain matching depends on sniffing and can miss encrypted names. No always-on support or kill switch is implemented. Regular connectivity can resume during failure or reconnection. There is no system proxy mode, automatic failover, throughput testing, exit IP lookup, GeoIP index, Russian localization or Mac menu bar.

## Device verification

1. On API 33 and API 35+, import synthetic links, star a server, restart and verify persistence. Try a broken subscription refresh and check that the previous group survives.
2. With a controlled test endpoint, deny VPN access, retry, then verify the foreground notification and disconnect action. Verify IPv4, IPv6 and DNS using destination and authoritative DNS logs.
3. Exercise Wi-Fi to cellular changes, screen lock, revocation and server switches. Check that the previous TUN and notification disappear on stop. Test upstream failure and confirm what traffic goes direct.
4. Verify package exclusions, LAN bypass, exact and suffix domain rules independently. In proxy mode compare a configured client with an unconfigured app and verify both HTTP and SOCKS.
