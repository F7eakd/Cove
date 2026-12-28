<img src="Previews/Dark.png" width="88" alt="Cove Dark"> <img src="Previews/White.png" width="88" alt="Cove White">

# Cove

[По-русски](README.ru.md)

A menu bar proxy client for Intel and Apple silicon Macs running macOS 14 or later. Import a subscription or individual server links, keep favorites at the top and switch servers without opening the main window. You supply your own servers.

**[Download Cove 0.9.1 for Apple silicon](https://github.com/F7eakd/Cove/releases/download/v0.9.1/Cove-0.9.1-macOS-arm64.zip)** · **[Intel (x86_64)](https://github.com/F7eakd/Cove/releases/download/v0.9.1/Cove-0.9.1-macOS-x86_64.zip)** · macOS 14+

![Home dashboard](Previews/home.png)

| Servers | Subscriptions |
| --- | --- |
| ![Grouped servers and latency](Previews/servers.png) | ![Subscriptions and usage](Previews/subscriptions.png) |

## Getting started

Unzip the download and move Cove.app to Applications. If upgrading, disconnect and quit the previous version first. The app includes the engines, geographic data and helper. It is ad hoc signed and has not been notarized by Apple. macOS may require approval on first launch.

Choose **Dark** or **White** in **Settings → Dock icon**. Finder keeps the dark icon. In the menu bar, two waves mean disconnected, three mean connected and dashed waves indicate a transition.

Press **⌘V** outside a text field in the main window or click **Paste** in **Subscriptions** to import an HTTPS subscription, share links, Base64 or JSON. Use **Add Subscription** on that tab for files, a custom name or a manual format choice. A bare HTTPS host with a port is treated as a proxy. Choose **Subscription** to override this. Pick a server under **Servers**, select a mode and connect.

Switch modes from Home while connected. Cove reconnects automatically. Switching away from TUN pauses app rules until you return to TUN. If you have only app rules and no domains, the proxy will forward all requests it receives. Changing modes with an active kill switch requires confirmation before releasing the firewall. The sidebar contains **Kill switch**, **Bypass LAN** and **Auto switch**. Edit the local proxy port on Routing.

- **Proxy only** listens on port 18790 by default. Point your app at that HTTP or SOCKS5 proxy.
- **System proxy** changes macOS proxy settings. Apps that ignore those settings can still connect directly.
- **TUN** requires administrator approval to install the helper.

**The experimental kill switch clears existing firewall connection states across the Mac.** Remote sessions can drop. The lock can remain after disconnecting or quitting. Use **Release** to remove it. Restarting macOS also clears the temporary rules and ends protection. Live leak protection has not been verified.

## Dashboard

Home shows session totals, the combined transfer rate and a country marker based on the exit IP or known server IP. The laptop icon is schematic. The offline map uses [Natural Earth](https://www.naturalearthdata.com/) country data.

The yellow card shows the selected server’s subscription. You can add, refresh or delete subscriptions while connected. If a refresh or deletion removes the active profile, Cove keeps the running connection in memory until you disconnect or switch servers. Open **Subscriptions** for all plans. Usage comes from the provider’s `Subscription-Userinfo` header at import or refresh. Use the circular arrow to update the report without replacing servers, including for subscriptions imported before this update. Missing values appear as dashes. Used traffic is upload plus download. Days left round up to the next whole day.

**Quick switch** follows the selected server’s group, including its favorites. The waveform button pings this group. The server list and Quick Switch share results. Ranks appear as replies arrive. A dash means no measurement is available. The arrow opens the two-column server list.

## Server checks

**Ping All** tests each distinct server once and ranks replies within each group. Batch checks share proxy engines and time HTTPS requests with a three-second timeout. For a slower connection, use the individual ping button for an eight-second check. Unreachable servers come last. Favorites stay pinned. **Ping group** tests one group. Click a card’s chevron to check its IP or run a speed test.

After a failed ping, Cove disables speed tests, IP checks and Ping0 for that server. Click **No reply** to retry and restore the tools after a successful reply. **Hide unreachable** filters failed profiles without hiding untested servers. Batch pings still include hidden profiles.

For an untested server, Cove checks HTTPS reachability before transferring any speed-test payload. A speed test sends 3 MB and downloads 10 MB through the selected server using Cloudflare. If a transfer fails, Cove can retry through the same proxy using the LibreSpeed service at ams.speedtest.clouvider.net (10 MiB download, 3 MB upload). A retry uses extra data. Both services can see the proxy exit IP. Automatic switching is off by default. When enabled, it checks connectivity through the proxy using Google and Cloudflare. Both can see the exit IP. See [network behavior and limitations](NOTES.md) before relying on a routing mode.

## Source

Install Xcode Command Line Tools and Python 3. Run `bash build.sh` and then `bash check.sh`. The build defaults to the host architecture. To cross-compile, run `export COVE_ARCH=x86_64` or `export COVE_ARCH=arm64` before both commands. The build downloads [upstream components](Release/Components.txt) and verifies [pinned checksums](Release/Upstream.sha256).

The [Android 13+ port](Android/README.md) is experimental. This release contains no APK.
