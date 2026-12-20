# Cove

[По-русски](README.ru.md)

A menu bar proxy client for Apple silicon Macs running macOS 14 or later. Import a subscription or individual server links, keep favorites at the top and switch servers without opening the main window. You supply your own servers.

## Getting started

[Download the Cove 0.9 build kit](https://github.com/F7eakd/Cove/releases/download/v0.9/Cove-0.9-macOS-arm64-kit.zip). It includes the compiled Mac client, helper and supervisor. **You need a compatible local copy of Happ or Cove** for the engines and geographic data. The kit checks the exact files listed in [SHA256SUMS](Release/SHA256SUMS). A different version may fail this check.

Unzip the kit. With Xcode Command Line Tools and Python 3 installed, open Terminal in the extracted folder and run `bash Assemble.command`. To select an installation explicitly, run `bash Assemble.command /Applications/Cove.app` or supply the path to Happ. Move the resulting Cove.app to Applications. The app is ad hoc signed and has not been notarized by Apple.

Click **+** to add an HTTPS subscription, paste links or import a UTF-8 file. Pick a server under **Servers**, select a mode and connect.

- **Local proxy** listens on port 18790 by default. Point your app at that HTTP or SOCKS5 proxy.
- **System proxy** changes macOS proxy settings. Apps that ignore those settings can still connect directly.
- **TUN** requires administrator approval to install the helper.

**The experimental kill switch clears existing firewall connection states across the Mac.** Remote sessions can drop. The lock can remain after disconnecting or quitting. Use **Release** to remove it. Restarting macOS also clears the temporary rules and ends protection. Live leak protection has not been verified.

## Server checks

A speed test sends 3 MB and downloads 10 MB through the selected server using Cloudflare. Automatic switching is off by default. When enabled, it checks connectivity through the proxy using Google and Cloudflare. Both can see the exit IP. See [network behavior and limitations](NOTES.md) before relying on a routing mode.

## Source

For macOS, install Happ in Applications and use Xcode Command Line Tools, Python 3 and OpenSSL. Run `bash build.sh` followed by `bash check.sh`. The scripts expect the engine layout and signing identity checked in `prepare.sh` and `verify.py`.

The [Android 13+ port](Android/README.md) is experimental. This release contains no APK.
