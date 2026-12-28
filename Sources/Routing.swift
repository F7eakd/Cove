import Darwin
import Foundation

enum Mode: String, Codable, CaseIterable {
  case local = "Local proxy"
  case system = "System proxy"
  case tunnel = "TUN"
  var title: String {
    switch self {
    case .local: return "Proxy only"
    case .system: return "System proxy"
    case .tunnel: return "TUN"
    }
  }
  var description: String {
    switch self {
    case .local: return "Use HTTP or SOCKS5 at 127.0.0.1 in the apps you configure."
    case .system: return "Route apps that follow the macOS proxy settings."
    case .tunnel:
      return
        "Route IP traffic through a virtual interface. macOS will ask for administrator access."
    }
  }
}
enum Policy: String, Codable, CaseIterable {
  case bypass = "Bypass selected"
  case only = "Proxy selected only"
}
struct Rules: Codable, Equatable {
  var mode: Mode = .local
  var policy: Policy = .bypass
  var port = 18790
  var apps = [String]()
  var domains = ""
  var local = true
  var locked = false
  var effective: Rules {
    if !locked && mode != .tunnel && !apps.isEmpty {
      var proxy = self
      proxy.apps = []
      if proxy.policy == .only && proxy.terms.isEmpty { proxy.policy = .bypass }
      return proxy
    }
    guard locked else { return self }
    var strict = self
    strict.policy = .bypass
    strict.local = false
    strict.domains = ""
    strict.apps = []
    return strict
  }
  var terms: [String] {
    domains.lowercased().split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(String.init)
  }
  func validate() throws {
    guard (1024...65535).contains(port) else {
      throw Problem("Choose a local port from 1024 to 65535.")
    }
    if policy == .only && terms.isEmpty && apps.isEmpty {
      throw Problem("Select an app or enter a domain to proxy.")
    }
    if !apps.isEmpty && mode != .tunnel {
      throw Problem("Use TUN for app rules, or remove the app list.")
    }
    guard terms.count <= 2000, apps.count <= 300 else {
      throw Problem("Limit this profile to 2,000 destinations and 300 apps.")
    }
  }
  func destinationRules(_ target: String) throws -> [JSON] {
    var exact = [String]()
    var suffix = [String]()
    var ip = [String]()
    for token in terms {
      let parts = token.split(separator: "/", omittingEmptySubsequences: false)
      var addr = in6_addr()
      let bits =
        inet_pton(AF_INET6, String(parts[0]), &addr) == 1
        ? 128 : (inet_pton(AF_INET, String(parts[0]), &addr) == 1 ? 32 : 0)
      if bits > 0 {
        guard parts.count == 1 || (parts.count == 2 && (0...bits).contains(Int(parts[1]) ?? -1))
        else { throw Problem("Invalid network prefix.") }
        ip.append(parts.count == 1 ? token + "/\(bits)" : token)
        continue
      }
      var value = token
      if value.hasPrefix("*.") { value.removeFirst(2) }
      if value.hasPrefix("=") { value.removeFirst() }
      guard value.count <= 253,
        value.range(of: "^[a-z0-9_-]+(\\.[a-z0-9_-]+)*$", options: .regularExpression) != nil
      else { throw Problem("Enter a host name, IP or CIDR without a URL path.") }
      if token.hasPrefix("=") { exact.append(value) } else { suffix.append(value) }
    }
    var result = [JSON]()
    for (key, values) in [("domain", exact), ("domain_suffix", suffix), ("ip_cidr", ip)]
    where !values.isEmpty {
      result.append([key: values, "outbound": target])
    }
    if !apps.isEmpty {
      #if COVE_HELPER
        // Do not follow client-provided paths from the system service.
        let paths = Set(apps)
      #else
        let paths = Set(apps + apps.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path })
      #endif
      let patterns =
        paths
        .sorted().map {
          "^"
            + NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: "\\/", with: "/")
            + "/"
        }
      result.append(["process_path_regex": patterns, "outbound": target])
    }
    return result
  }
  func router(upstream: Int, shield: Endpoint? = nil, meter: Meter? = nil) throws -> Data {
    try validate()
    if locked
      && (shield == nil || mode != .tunnel || !apps.isEmpty || !terms.isEmpty || policy != .bypass
        || local)
    {
      throw Problem("The kill switch needs full TUN routing without exceptions.")
    }
    var inbound: JSON = [
      "type": "mixed", "tag": "local", "listen": "127.0.0.1", "listen_port": port,
      "set_system_proxy": mode == .system,
    ]
    let normal = policy == .bypass ? "proxy" : "direct"
    let selected = policy == .bypass ? "direct" : "proxy"
    var decisions = [JSON]()
    if mode == .tunnel {
      inbound = [
        "type": "tun", "tag": "tunnel", "address": ["172.29.231.1/30", "fd00:198:18::1/126"],
        "auto_route": true, "stack": "mixed", "mtu": 1400,
      ]
      if let shield {
        inbound["interface_name"] = "utun87"
        inbound["route_exclude_address"] = [shield.ip + (shield.ip.contains(":") ? "/128" : "/32")]
      }
      decisions.append(["process_name": ["cove-xray", "cove-node"], "outbound": "direct"])
    }
    if !terms.isEmpty || mode == .tunnel {
      decisions.append(["action": "sniff", "timeout": "300ms"])
    }
    if mode == .tunnel {
      decisions.append(["port": 53, "action": "hijack-dns"])
      decisions.append(["protocol": "dns", "action": "hijack-dns"])
    }
    if local { decisions.append(["ip_is_private": true, "outbound": "direct"]) }
    decisions += try destinationRules(selected)
    let route: JSON = [
      "auto_detect_interface": mode == .tunnel, "rules": decisions, "final": normal,
    ]
    let proxy: JSON = [
      "type": "socks", "tag": "proxy", "server": "127.0.0.1", "server_port": upstream,
      "version": "5",
    ]
    var config: JSON = [
      "log": ["level": "error"], "inbounds": [inbound],
      "outbounds": [proxy, ["type": "direct", "tag": "direct"]], "route": route,
    ]
    if let meter, mode != .tunnel { config["experimental"] = ["clash_api": meter.config] }
    if mode == .tunnel {
      if locked {
        config["dns"] =
          [
            "servers": [
              ["type": "https", "tag": "secure", "server": "1.1.1.1", "detour": "proxy"]
            ], "reverse_mapping": true, "final": "secure",
          ] as JSON
      } else {
        config["dns"] =
          [
            "servers": [
              ["type": "local", "tag": "local"],
              ["type": "https", "tag": "secure", "server": "1.1.1.1", "detour": "proxy"],
            ], "reverse_mapping": true,
            "rules": [["process_name": ["cove-xray", "cove-node"], "server": "local"] as JSON],
            "final": normal == "proxy" ? "secure" : "local",
          ] as JSON
      }
    }
    return try encodeJSON(config)
  }
}

extension Server {
  func backend(port: Int) throws -> Data {
    guard let out = try JSONSerialization.jsonObject(with: config) as? JSON else {
      throw Problem("Invalid server configuration.")
    }
    if core == "xray" {
      let socks: JSON = [
        "listen": "127.0.0.1", "port": port, "protocol": "socks",
        "settings": ["udp": true, "auth": "noauth"] as JSON,
      ]
      return try encodeJSON(
        ["log": ["loglevel": "error"], "inbounds": [socks], "outbounds": [out]] as JSON)
    }
    let socks: JSON = ["type": "socks", "listen": "127.0.0.1", "listen_port": port]
    return try encodeJSON(
      ["log": ["level": "error"], "inbounds": [socks], "outbounds": [out]] as JSON)
  }
}
