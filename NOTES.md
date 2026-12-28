# Cove · Development notes and version history

Open Cove from your home Applications folder. Use **+** to add an HTTPS subscription, paste share links or import a UTF-8 file. Select a server in **Servers**, save a mode under **Routing**, then use the power button. Subscription refresh is manual. A failed download keeps the previous group. A partial import shows how many entries were skipped. Imported server definitions become individual outbounds. Cove supplies the listeners, DNS and routing. The profile library uses AES-GCM with a login Keychain key.

## Modes

- **Local proxy** starts a loopback HTTP and SOCKS5 listener on port 18790 by default. Configure the client app to use it. DNS performed by the client before proxying may use the regular network.
- **System proxy** requests macOS proxy settings for apps that honor them. Cove checks for existing proxy settings before connecting. Other apps can connect directly.
- **TUN** installs a privileged helper on first use with macOS administrator approval. App rules match executables inside the selected .app paths. A domain or application match is sufficient. Bare domains include subdomains. An equals sign selects a single host. Local network bypass takes precedence. Split routing intentionally permits direct connections. Full routing uses Cloudflare DNS over HTTPS via the proxy. The tunnel endpoint itself can require a system DNS lookup in regular mode.
- **TUN with kill switch** requires a numeric endpoint and fixed port. Use the provider's IP-based configuration with its original TLS server name. Exceptions are suspended. DNS goes through the upstream proxy. The firewall permits loopback, utun87, and the selected server IP, port and transport. Any process can reach that endpoint. Subscriptions are retrieved over the current network when you add or refresh them.

## Before enabling the firewall

The kill switch is experimental. Activation clears existing PF connection states across the Mac. Use it at the Mac itself, since remote sessions can disconnect. The lock is designed to persist across tunnel failure, disconnect and quit until released or the Mac restarts. On disconnect, select **Release** in Cove and authorize removal. If Cove is unavailable, restarting macOS clears the temporary rules. A restart also ends protection. The menu shows a lock request based on the session marker. Other software or macOS can change PF rules independently. Running indicates that local components started. Verify actual traffic before relying on them.

## Checks and boundaries

The automated checks use synthetic example servers. They validate configurations with the two engines, check PF syntax without loading rules, and check shell syntax. Live traffic, failure under load, DNS/IPv6 egress, sleep, interface changes, system proxy restoration, Keychain and battery use need validation on a real connection. A local validation should include a controlled IPv4 and IPv6 destination, authoritative DNS logs, an interrupted upstream and a Wi-Fi change. Check that the observed source is the intended exit and that no requests arrive during failure.

Cove accepts common VLESS, VMess, Trojan, Shadowsocks, SOCKS, HTTP(S), Hysteria, TUIC, AnyTLS and WireGuard links. Provider-specific options, chains, encrypted Happ links and its local database are outside the supported import set. Keep the existing provider client available until compatibility is confirmed.

## Rebuild

Run `./build.sh` and `./check.sh` from this folder. Building requires Command Line Tools and Python 3. The build downloads pinned upstream components and verifies their SHA-256 checksums. The native executable is ad hoc signed. The PF integration is for this local build. Apple advises using Network Extension in distributed VPN software.

## Cove 0.5

Use the mode menu on Home, in Routing or in the menu bar. Choosing a mode saves it immediately and reconnects an active session. Other routing edits stay pending until Apply. Selecting another server reconnects immediately. This interrupts existing transfers. Without the firewall lock, regular network access may resume during the change. App exceptions require TUN. Release an active firewall lock explicitly before switching to a less restrictive mode.

Home and the menu bar show elapsed time and session totals. TUN uses the virtual interface byte counters. Proxy modes use sing-box totals through an authenticated loopback controller with a random port and secret. These measurements include different overhead. The exit address comes from a single ipify lookup through the upstream SOCKS proxy when the connection starts. It represents the proxy path even when an app bypasses it.

Flags use a local country index built from geoip.dat and describe server addresses, which can differ from exit addresses. For hostnames, Ping or Check IP resolves an address using the current system resolver. Ping measures time to the first byte of a successful HTTPS 204 response from www.gstatic.com through a profile. It includes proxy setup, remote resolution, TLS and the destination response. It excludes local worker startup. An unavailable test destination can cause a failed result even with a working server. Ping All tests the full group with up to three concurrent probes. Click the progress counter to stop after current probes. The firewall lock permits testing only the active connection.

Check IP uses the free Proxycheck service without a key. Successful scores are cached in memory per address for ten minutes. The separate Ping0 link opens the endpoint IP report at ping0.cc in your default browser. If you enter a paid Ping0 key in Settings, checks use the Ping0 API instead. Each check can use a paid request. The key is stored inside the encrypted profile library. API checks use the current proxy when connected. Browser reports follow the browser’s own routing. The endpoint IP can differ from the exit IP. Ping All never requests a risk score.

Settings offers English, Russian and Simplified Chinese. On first launch of this release Cove requests registration as a macOS login item. Change Open at login in Settings or in the menu bar. This opens Cove without starting a tunnel.

## Cove 0.6 permissions

Cove reads the profile encryption key from the login Keychain when it opens an encrypted library, or creates one on the first save. It reuses that key in memory for the process lifetime. No administrator password is stored. The app is ad hoc signed by default. A changed build can prompt again for Keychain access. A developer can supply COVE_SIGN_IDENTITY to build.sh for a persistent signing identity.

Settings → Tunnel helper → Install registers a launchd Mach service for the installing account. First TUN connection also offers installation. The app and service require matching pinned build hashes on macOS 14.4 and later. The older signing API can reject ad hoc builds on earlier versions. A changed app hash requires an administrator to approve the new installation. The system service runs on demand and is scheduled to exit about 30 seconds after completing an operation. Local and System proxy modes run without the helper.

The installation stages and checks three binaries before copying them under /Library/PrivilegedHelperTools/local.cove.network.tunnel. Its job is /Library/LaunchDaemons/local.cove.network.tunnel.plist. To uninstall, disconnect, release any firewall lock and select Remove in Settings. Remove the helper before deleting the app. If a prior build left a firewall lock in place, releasing it may require a separate macOS administrator prompt.

check.sh exercises anonymous local XPC with matching and mismatched code hashes and a different expected user ID. It uses invalid payloads. It does not install a daemon, authenticate to Keychain, load firewall rules or change the current connection.

## Cove 0.7 speed test

In Servers, click Speed test on a profile to begin immediately. Cove makes one 10 MB download and one 3 MB synthetic upload to speed.cloudflare.com, plus network overhead. If Cloudflare fails, Cove can retry through Clouvider’s LibreSpeed endpoint in Amsterdam. Both services can see the exit IP. It uses the profile’s SOCKS connection for both transfers. Testing an inactive profile creates a temporary backend without changing the system proxy or TUN. With the firewall lock active, only the connected profile can be tested.

Results are single-transfer application throughput in decimal Mbps. The elapsed time includes the request and response after proxy and TLS setup. Slow responses can lower the estimate, especially on high-latency links. Each direction has a 25-second timeout. Missing or partial transfers appear as a dash. Stop cancels the running test and retains prior results. Speeds are held in memory until Cove closes. Ping All never performs a speed test.

## Cove 0.8 server list

Use the star beside a server to move it to Favorites in both the Servers tab and the menu bar. Click a group name to collapse or expand it. Search temporarily reveals matching servers. Starred servers are still included in Ping All for their original subscription. Favorites and collapsed groups are stored with the encrypted profiles. If credentials change, the star can follow a unique match by protocol, host and display name.

Ping results below 100 ms are green, 100–249 ms are orange and 250 ms or higher are red. A failed test says No reply. Download results are blue and uploads are purple.

## Cove 0.9 automatic server switching

Enable Auto switch in the sidebar and allow notifications. It is off by default. While connected, a reusable ephemeral HTTPS client checks a small 204 endpoint through the active SOCKS backend roughly every minute (two minutes in Low Power Mode). It pauses during sleep, skips checks without a usable network path and waits for manual performance tests. Google and Cloudflare see the IP of the proxy exit during their checks. Two different checks must fail before Cove sends one outage notification.

Cove measures up to three alternate profiles at a time across saved subscriptions. It stops starting new tests after 20 seconds, waits for current ones to finish and rechecks the active server before switching. It uses the lowest successful time from that scan. If no server responds it backs off to five minutes, or ten in Low Power Mode. A switch reconnects the network session. Without the firewall lock, regular traffic may resume during reconnection.

With the firewall lock, Cove cannot race unrelated addresses. It ranks eligible encrypted, fixed-IP profiles using pings from this app session and tries unmeasured profiles in list order. It retains the lock and checks the new connection immediately after startup. Three automatic reconnects without recovery pause switching for that incident. Manual disconnect cancels monitoring. This feature handles unresponsive proxy connections, not a local engine crash or denied TUN authorization.

## Android 13+

The [Android source port](Android/README.md) has its own build and verification instructions.
