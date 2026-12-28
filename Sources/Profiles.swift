import CryptoKit
import Foundation

typealias JSON = [String: Any]
struct Problem: LocalizedError {
  let message: String
  init(_ text: String) { message = text }
  var errorDescription: String? { message }
}
func encodeJSON(_ obj: Any) throws -> Data {
  guard JSONSerialization.isValidJSONObject(obj) else {
    throw Problem("Invalid profile structure.")
  }
  return try JSONSerialization.data(
    withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes])
}
func decode64(_ value: String) -> String? {
  var s = value.filter { !$0.isWhitespace }.replacingOccurrences(of: "-", with: "+")
    .replacingOccurrences(of: "_", with: "/")
  s += String(repeating: "=", count: (4 - s.count % 4) % 4)
  guard let d = Data(base64Encoded: s) else { return nil }
  return String(data: d, encoding: .utf8)
}
struct Server: Identifiable, Codable, Hashable {
  let name: String, host: String, kind: String, core: String
  let config: Data
  // SwiftUI reads this key repeatedly during live reordering. Derive it once per profile.
  let id: String
  private enum CodingKeys: CodingKey { case name, host, kind, core, config }
  private static func identity(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    name = try c.decode(String.self, forKey: .name)
    host = try c.decode(String.self, forKey: .host)
    kind = try c.decode(String.self, forKey: .kind)
    core = try c.decode(String.self, forKey: .core)
    config = try c.decode(Data.self, forKey: .config)
    id = Self.identity(config)
  }
  init(_ label: String, _ host: String, _ kind: String, _ core: String, _ obj: JSON) throws {
    self.name = label.isEmpty ? host : String(label.prefix(150))
    self.host = host
    self.kind = kind
    self.core = core
    self.config = try encodeJSON(obj)
    self.id = Self.identity(config)
  }
}
struct PlanUsage: Codable, Equatable {
  let upload: Int64?
  let download: Int64?
  let total: Int64?
  let expires: Date?
  let reported: Date

  init?(_ header: String?, now: Date = Date()) {
    guard let header else { return nil }
    var fields = [String: Int64]()
    for entry in header.split(whereSeparator: { $0 == ";" || $0 == "," }) {
      let pair = entry.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      if pair.count == 2, let value = Int64(pair[1]), value >= 0 {
        fields[pair[0].lowercased()] = value
      }
    }
    upload = fields["upload"]
    download = fields["download"]
    total = fields["total"]
    if let timestamp = fields["expire"], timestamp > 0, timestamp <= 253402300799 {
      expires = Date(timeIntervalSince1970: Double(timestamp))
    } else { expires = nil }
    reported = now
    guard upload != nil || download != nil || total != nil || expires != nil else { return nil }
  }
  var used: Int64? {
    guard let upload, let download, upload <= Int64.max - download else { return nil }
    return upload + download
  }
  var remaining: Int64? {
    guard let total, total > 0, let used else { return nil }
    return max(0, total - used)
  }
  func daysLeft(at date: Date) -> Int? {
    expires.map { max(0, Int(ceil($0.timeIntervalSince(date) / 86400))) }
  }
}

struct Group: Codable, Identifiable {
  var id = UUID()
  var name: String
  var source: String?
  var servers: [Server]
  var updated = Date()
  var skipped = 0
  var usage: PlanUsage?
}
enum Importer {
  static func unsupported(_ text: String) -> Bool {
    let label = text.lowercased().replacingOccurrences(of: "+", with: " ")
    return ["app is not supported", "app not supported", "unsupported app", "unsupported client",
      "client is not supported", "application is not supported", "приложение не поддерживается",
      "неподдерживаемое приложение", "клиент не поддерживается"].contains { label.contains($0) }
  }
  static let rejected = Problem("The provider sent an unsupported-app notice instead of servers. Check device registration or request an Xray JSON or Base64 export.")
  static func usable(_ nodes: [Server], skipped: Int) throws -> ([Server], Int) {
    let valid = nodes.filter { !unsupported($0.name) }
    guard !valid.isEmpty else { throw rejected }
    var seen = Set<String>()
    return (valid.filter { seen.insert($0.id).inserted }, skipped + nodes.count - valid.count)
  }
  // Subscriptions may supply connection parameters, never local file inputs.
  static func validateData(_ object: Any) throws {
    if let map = object as? JSON {
      for (key, value) in map {
        let name = key.lowercased().replacingOccurrences(of: "_", with: "")
        if name.hasSuffix("file") || name.hasSuffix("filepath")
          || [
            "certificatepath", "keypath", "privatekeypath", "clientkeypath",
            "clientcertificatepath", "keylog", "keylogpath", "masterkeylog", "dialerproxy",
            "detour", "sockopt", "downloadsettings", "proxysettings", "externalcontroller",
            "command", "executepath", "certificateprovider",
          ].contains(name)
        {
          throw Problem("This outbound uses local files, a chain or unsupported socket options.")
        }
        try validateData(value)
      }
    } else if let list = object as? [Any] {
      for item in list { try validateData(item) }
    }
  }
  static func unwrap(_ s: String) -> String {
    var v = s.trimmingCharacters(in: .whitespacesAndNewlines)
    for prefix in ["happ://add/", "happ://import/", "happ://add?url=", "happ://import?url="]
    where v.prefix(prefix.count).lowercased() == prefix {
      v = String(v.dropFirst(prefix.count))
      if !v.contains("://") { v = v.removingPercentEncoding ?? v }
      break
    }
    return v
  }
  static func parse(_ raw: String, depth: Int = 0) throws -> ([Server], Int) {
    let s = unwrap(raw.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}")))
    guard depth < 3, !s.isEmpty, s.utf8.count <= 8_388_608 else {
      throw Problem("Enter a server link or a subscription of up to 8 MB.")
    }
    if s.lowercased().hasPrefix("happ://crypt") {
      throw Problem(
        "This is an encrypted Happ subscription. Ask the provider for a standard subscription URL or an Xray JSON export."
      )
    }
    if s.first == "[" || s.first == "{" {
      let item = try JSONSerialization.jsonObject(with: Data(s.utf8))
      let items = item as? [JSON] ?? [item as? JSON ?? [:]]
      var servers: [Server] = []
      var skipped = 0
      for profile in items {
        let outs = profile["outbounds"] as? [JSON] ?? [profile]
        for var out in outs {
          let x = out["protocol"] as? String
          let type = x ?? out["type"] as? String ?? ""
          if ["direct", "block", "dns", "freedom", "blackhole", "selector", "urltest", "loopback"]
            .contains(type)
          {
            continue
          }
          guard
            [
              "vless", "vmess", "shadowsocks", "trojan", "socks", "http", "wireguard", "hysteria",
              "hysteria2", "tuic", "anytls", "shadowtls", "ssh", "naive", "shadowsocksr", "mieru",
            ].contains(type)
          else {
            skipped += 1
            continue
          }
          let settings = out["settings"] as? JSON
          let remote = (settings?["vnext"] as? [JSON] ?? settings?["servers"] as? [JSON])?.first
          let host = out["server"] as? String ?? remote?["address"] as? String ?? type
          let name = profile["remarks"] as? String ?? out["tag"] as? String ?? host
          do { try validateData(out) } catch {
            skipped += 1
            continue
          }
          out["tag"] = "exit"
          servers.append(try Server(name, host, type, x == nil ? "sing-box" : "xray", out))
        }
      }
      guard !servers.isEmpty else {
        throw Problem("No supported outbound in this JSON. Import a server or an outbound list.")
      }
      return try usable(servers, skipped: skipped)
    }
    if !s.contains("://"), let decoded = decode64(s) { return try parse(decoded, depth: depth + 1) }
    if !s.contains("://"), unsupported(String(s.prefix(2048))) { throw rejected }
    var result: [Server] = []
    var skipped = 0
    for line in s.split(whereSeparator: { $0.isNewline }) {
      let entry = String(line).trimmingCharacters(in: .whitespaces)
      if entry.isEmpty || entry.hasPrefix("#") { continue }
      do { result.append(try link(entry)) } catch {
        if !s.contains("\n") { throw error }
        skipped += 1
      }
    }
    guard !result.isEmpty else {
      throw Problem(
        "No usable server links. Try a Base64 subscription, share links or an outbound JSON export."
      )
    }
    return try usable(result, skipped: skipped)
  }
  static func link(_ raw: String) throws -> Server {
    var s = raw
    let bad = Problem("Incomplete or unsupported server link.")
    var vm: [String: String] = [:]
    if s.hasPrefix("vmess://"), let body = decode64(String(s.dropFirst(8).prefix { $0 != "#" })),
      let d = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? JSON
    {
      vm = d.mapValues { String(describing: $0) }
      guard let host = vm["add"], let port = vm["port"], let id = vm["id"] else { throw bad }
      let addr = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
      s = "vmess://\(id)@\(addr):\(port)"
    }
    if s.hasPrefix("ss://") && !s.contains("@") {
      let parts = s.dropFirst(5).split(separator: "#", maxSplits: 1)
      guard let first = parts.first, let clear = decode64(String(first)) else { throw bad }
      s = "ss://" + clear + (parts.count > 1 ? "#" + parts[1] : "")
    }
    guard let c = URLComponents(string: s), var scheme = c.scheme?.lowercased(), let h = c.host,
      !h.isEmpty
    else { throw bad }
    let host = h.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    guard !host.isEmpty, !host.contains(where: { $0.isWhitespace }) else { throw bad }
    if ["http", "https"].contains(scheme),
      (!["", "/"].contains(c.path) || (scheme == "http" && c.query != nil && c.user == nil)) {
      throw Problem("Use an HTTPS subscription URL. For a server link, choose Paste configuration.")
    }
    let port =
      c.port ?? (["https", "hysteria2", "hy2", "tuic", "anytls"].contains(scheme) ? 443 : 0)
    guard (1...65535).contains(port) else { throw bad }
    let name = vm["ps"] ?? c.fragment ?? host
    var q = [String: String]()
    for item in c.queryItems ?? [] { q[item.name] = item.value ?? "" }
    var user = c.user ?? ""
    var pass = c.password ?? ""
    if ["socks5", "socks4", "socks5h"].contains(scheme) { scheme = "socks" }
    if scheme == "hy2" { scheme = "hysteria2" }
    if scheme == "ss" || scheme == "socks", pass.isEmpty, let clear = decode64(user),
      let sep = clear.firstIndex(of: ":")
    {
      user = String(clear[..<sep])
      pass = String(clear[clear.index(after: sep)...])
    }
    let secret = pass.isEmpty ? user : (user.isEmpty ? pass : user + ":" + pass)
    let sni = q["sni"] ?? q["peer"] ?? vm["sni"] ?? q["host"] ?? host
    let alpn = (q["alpn"] ?? vm["alpn"] ?? "").split(separator: ",").map(String.init)
    let insecure = ["1", "true"].contains(q["allowInsecure"] ?? q["insecure"] ?? "")
    if ["tuic", "hysteria2", "hysteria", "anytls", "socks", "http", "https", "ss"].contains(scheme)
    {
      var out: JSON = ["type": scheme, "server": host, "server_port": port, "tag": "exit"]
      var tls: JSON = ["enabled": true, "server_name": sni, "insecure": insecure]
      if !alpn.isEmpty { tls["alpn"] = alpn }
      switch scheme {
      case "ss":
        guard !user.isEmpty, !pass.isEmpty else { throw bad }
        out["type"] = "shadowsocks"
        out["method"] = user
        out["password"] = pass
        if let p = q["plugin"] {
          let x = p.split(separator: ";", maxSplits: 1)
          out["plugin"] = x.first.map(String.init)
          if x.count > 1 { out["plugin_opts"] = String(x[1]) }
        }
      case "socks", "http", "https":
        if !user.isEmpty {
          out["username"] = user
          out["password"] = pass
        }
        if raw.hasPrefix("socks4://") { out["version"] = "4" }
        if scheme == "https" {
          out["type"] = "http"
          out["tls"] = tls
        }
      case "tuic":
        out["uuid"] = user
        out["password"] = pass
        out["tls"] = tls
        out["congestion_control"] = q["congestion_control"] ?? "cubic"
      case "hysteria":
        out["auth_str"] = q["auth"] ?? secret
        out["tls"] = tls
        out["up_mbps"] = Int(q["upmbps"] ?? "10")
        out["down_mbps"] = Int(q["downmbps"] ?? "50")
      default:
        out["password"] = secret
        out["tls"] = tls
        if let obfs = q["obfs"] {
          out["obfs"] = ["type": obfs, "password": q["obfs-password"] ?? ""]
        }
      }
      return try Server(name, host, scheme, "sing-box", out)
    }
    if scheme == "wireguard" || scheme == "wg" {
      guard let key = q["publickey"] ?? q["publicKey"], !user.isEmpty, let address = q["address"]
      else { throw bad }
      var peer: JSON = ["publicKey": key, "endpoint": "\(h):\(port)"]
      peer["preSharedKey"] = q["presharedkey"]
      var settings: JSON = [
        "secretKey": user, "peers": [peer], "address": address.components(separatedBy: ","),
        "mtu": Int(q["mtu"] ?? "") ?? 1420,
      ]
      settings["reserved"] = q["reserved"]?.split(separator: ",").compactMap { Int($0) }
      return try Server(
        name, host, "wireguard", "xray",
        ["protocol": "wireguard", "tag": "exit", "settings": settings])
    }
    guard ["vless", "vmess", "trojan"].contains(scheme), !secret.isEmpty else { throw bad }
    var net = q["type"] ?? vm["net"] ?? "tcp"
    if net == "h2" || net == "http" {
      throw Problem("Legacy HTTP/2 links require a compatible provider export.")
    }
    if net == "splithttp" { net = "xhttp" }
    let security = q["security"] ?? (vm["tls"] == "tls" || scheme == "trojan" ? "tls" : "none")
    var stream: JSON = ["network": net, "security": security]
    if security == "tls" || security == "reality" {
      var tls: JSON = ["serverName": sni, "fingerprint": q["fp"] ?? vm["fp"] ?? "chrome"]
      if security == "reality" {
        guard let pbk = q["pbk"] else { throw bad }
        tls["publicKey"] = pbk
        tls["shortId"] = q["sid"] ?? ""
        tls["spiderX"] = q["spx"] ?? ""
        tls["mldsa65Verify"] = q["pqv"]
      } else {
        if insecure { tls["allowInsecure"] = true }
        if !alpn.isEmpty { tls["alpn"] = alpn }
      }
      stream[security + "Settings"] = tls
    }
    let path = q["path"] ?? vm["path"] ?? "/"
    let header = q["host"] ?? vm["host"] ?? ""
    switch net {
    case "ws": stream["wsSettings"] = ["path": path, "host": header]
    case "grpc":
      stream["grpcSettings"] =
        [
          "serviceName": q["serviceName"] ?? vm["path"] ?? "", "multiMode": q["mode"] == "multi",
          "authority": q["authority"] ?? "",
        ] as JSON
    case "xhttp":
      var opts: JSON = ["path": path, "host": header, "mode": q["mode"] ?? "auto"]
      if let extra = q["extra"] {
        let value = try JSONSerialization.jsonObject(with: Data(extra.utf8))
        try validateData(value)
        opts["extra"] = value
      }
      stream["xhttpSettings"] = opts
    case "httpupgrade": stream["httpupgradeSettings"] = ["path": path, "host": header]
    case "kcp":
      stream["kcpSettings"] =
        ["seed": q["seed"] ?? path, "header": ["type": q["headerType"] ?? "none"]] as JSON
    case "tcp", "raw":
      if (q["headerType"] ?? vm["type"]) == "http" {
        stream["tcpSettings"] = [
          "header": [
            "type": "http", "request": ["path": [path], "headers": ["Host": [header]]] as JSON,
          ] as JSON
        ]
      }
    default: throw Problem("Unsupported link transport. Import the original Xray outbound JSON.")
    }
    var settings: JSON
    if scheme == "trojan" {
      settings = ["servers": [["address": host, "port": port, "password": secret] as JSON]]
    } else {
      var u: JSON = ["id": user]
      if scheme == "vmess" {
        u["alterId"] = Int(vm["aid"] ?? "") ?? 0
        u["security"] = vm["scy"] ?? "auto"
      } else {
        u["encryption"] = q["encryption"] ?? "none"
        u["flow"] = q["flow"] ?? ""
      }
      settings = ["vnext": [["address": host, "port": port, "users": [u]] as JSON]]
    }
    return try Server(
      name, host, scheme, "xray",
      ["protocol": scheme, "settings": settings, "streamSettings": stream, "tag": "exit"])
  }
}
