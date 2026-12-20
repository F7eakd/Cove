import Darwin
import Foundation

struct Endpoint: Codable {
  let ip: String
  let port: Int
  let udp: Bool
  static func family(_ value: String) -> String? {
    var address = in6_addr()
    if inet_pton(AF_INET, value, &address) == 1 { return "inet" }
    if inet_pton(AF_INET6, value, &address) == 1 { return "inet6" }
    return nil
  }
  init(_ server: Server) throws {
    let obj = try JSONSerialization.jsonObject(with: server.config) as? JSON ?? [:]
    let options = obj["settings"] as? JSON
    let peers = options?["vnext"] as? [JSON] ?? options?["servers"] as? [JSON] ?? []
    let peer = peers.first
    var addr = obj["server"] as? String ?? peer?["address"] as? String ?? ""
    var number = obj["server_port"] as? Int ?? peer?["port"] as? Int
    if let wg = (options?["peers"] as? [JSON])?.first?["endpoint"] as? String,
      let url = URLComponents(string: "udp://" + wg)
    {
      addr = url.host?.trimmingCharacters(in: CharacterSet(charactersIn: "[]")) ?? ""
      number = url.port
    }
    guard !addr.utf8.contains(0), Self.family(addr) != nil, let number,
      (1...65535).contains(number), number != 53, number != 853, peers.count <= 1
    else {
      throw Problem(
        "Kill switch requires one numeric server IP and a fixed port. Use the provider’s IP profile and keep its TLS server name."
      )
    }
    guard
      [
        "vless", "trojan", "vmess", "shadowsocks", "ss", "hysteria2", "hy2", "tuic", "anytls",
        "wireguard", "https", "hysteria",
      ].contains(server.kind)
    else {
      throw Problem("Choose an encrypted, fixed-endpoint transport for the kill switch.")
    }
    let stream = obj["streamSettings"] as? JSON
    let tls = (stream?["tlsSettings"] as? JSON) ?? (obj["tls"] as? JSON)
    let protected =
      ["tls", "reality"].contains(stream?["security"] as? String ?? "")
      || tls?["enabled"] as? Bool == true
    if (["vless", "trojan", "https", "anytls"].contains(server.kind) && !protected)
      || tls?["allowInsecure"] as? Bool == true || tls?["insecure"] as? Bool == true
      || ["none", "plain"].contains(obj["method"] as? String ?? "")
    {
      throw Problem("Use an encrypted profile with certificate verification enabled.")
    }
    ip = addr
    port = number
    let net = (obj["streamSettings"] as? JSON)?["network"] as? String ?? ""
    udp =
      ["hysteria2", "hysteria", "tuic", "wireguard"].contains(server.kind)
      || ["kcp", "quic"].contains(net)
  }
  var pf: String {
    let transport = udp ? "udp" : "tcp"
    return """
      pass out quick on lo0 all no state
      pass out quick on utun87 all no state
      pass out quick \(Self.family(ip)!) proto \(transport) from any to \(ip) port = \(port) keep state (if-bound)
      block drop out quick all

      """
  }
}
enum Shield {
  static let marker = "/var/run/cove-pf-token"
  static let anchor = "com.apple/000.cove"
  static var armed: Bool { FileManager.default.fileExists(atPath: marker) }
  static func install(_ endpoint: Endpoint) -> String {
    // Load only this anchor. Release only this session's PF enable reference.
    """
    pf=/sbin/pfctl
    marker=\(marker)
    rules=$($pf -sr)
    /bin/echo "$rules" | /usr/bin/grep -Fq 'anchor "com.apple/*"'
    if /bin/echo "$rules" | /usr/bin/grep -Eq '^pass .*quick'; then exit 75; fi
    /bin/echo '\(endpoint.pf)' | $pf -n -a \(anchor) -f -
    if [ ! -f "$marker" ]; then
      result=$($pf -E 2>&1)
      token=$(/bin/echo "$result" | /usr/bin/awk '/Token/ {print $NF}')
      case "$token" in ''|*[!0-9]*) exit 73;; esac
      /bin/echo "$token" > "$marker"
    fi
    /bin/echo '\(endpoint.pf)' | $pf -a \(anchor) -f -
    $pf -a \(anchor) -sr | /usr/bin/grep -q 'block drop out quick'
    $pf -si | /usr/bin/grep -q 'Status: Enabled'
    $pf -F states
    """
  }
  static var seal: String {
    """
    set -eu
    /bin/echo 'pass out quick on lo0 all no state
    block drop out quick all' | /sbin/pfctl -a \(anchor) -f -
    """
  }
  static var unlock: String {
    """
    set -eu
    test -f \(marker)
    token=$(/bin/cat \(marker))
    /sbin/pfctl -a \(anchor) -F rules
    /sbin/pfctl -X "$token"
    /bin/rm -f \(marker)
    """
  }
}
