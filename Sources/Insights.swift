import Darwin
import Foundation

func displayName(_ name: String, fallback: String) -> String {
  let clean = String(
    name.filter { c in
      !c.unicodeScalars.contains {
        $0.properties.isEmojiPresentation || $0.value == 0xfe0f || $0.value == 0x20e3
          || ($0.properties.isEmoji && $0.value > 127)
      }
    }
  ).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
  return clean.isEmpty ? fallback : clean
}
extension Server {
  var title: String { displayName(name, fallback: host) }
}
extension Group {
  var title: String { displayName(name, fallback: L("Servers")) }
}
enum Country {
  static let v4 = load(4), v6 = load(16)
  static func load(_ n: Int) -> Data {
    (try? Data(contentsOf: Engine.binary("country\(n)"), options: .mappedIfSafe)) ?? Data()
  }
  static func code(_ ip: String) -> String? {
    guard !ip.utf8.contains(0), let family = Endpoint.family(ip) else { return nil }
    let n = family == "inet" ? 4 : 16
    var addr = [UInt8](repeating: 0, count: n)
    guard inet_pton(n == 4 ? AF_INET : AF_INET6, ip, &addr) == 1 else { return nil }
    let data = n == 4 ? v4 : v6
    let size = n * 2 + 2
    return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> String? in
      guard let base = bytes.baseAddress else { return nil }
      var lo = 0
      var hi = data.count / size
      while lo < hi {
        let mid = (lo + hi) / 2
        if memcmp(base + mid * size, addr, n) <= 0 { lo = mid + 1 } else { hi = mid }
      }
      guard lo > 0 else { return nil }
      let end = (lo - 1) * size + n
      guard memcmp(base + end, addr, n) >= 0 else { return nil }
      return String(decoding: bytes[(end + n)..<(end + n + 2)], as: UTF8.self)
    }
  }
  static func flag(_ ip: String) -> String {
    guard let cc = code(ip) else { return "" }
    return cc.unicodeScalars.compactMap { UnicodeScalar($0.value + 127397).map(String.init) }
      .joined()
  }
}
struct Traffic: Equatable {
  var down: Int64
  var up: Int64
  static func format(_ n: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: n, countStyle: .decimal)
  }
  static func tunnel() -> Traffic? {
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0 else { return nil }
    defer { freeifaddrs(head) }
    var cursor = head
    var name: String?
    while let p = cursor {
      defer { cursor = p.pointee.ifa_next }
      if let addr = p.pointee.ifa_addr, addr.pointee.sa_family == AF_INET,
        addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1, { $0.pointee.sin_addr.s_addr })
          == inet_addr("172.29.231.1")
      {
        name = String(cString: p.pointee.ifa_name)
        break
      }
    }
    guard let name else { return nil }
    var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, Int32(if_nametoindex(name))]
    var size = 0
    guard mib[5] > 0, sysctl(&mib, 6, nil, &size, nil, 0) == 0,
      size >= MemoryLayout<if_msghdr2>.size
    else { return nil }
    var bytes = Data(count: size)
    return bytes.withUnsafeMutableBytes { raw -> Traffic? in
      guard sysctl(&mib, 6, raw.baseAddress, &size, nil, 0) == 0,
        size >= MemoryLayout<if_msghdr2>.size
      else { return nil }
      let msg = raw.loadUnaligned(as: if_msghdr2.self)
      guard msg.ifm_type == RTM_IFINFO2, msg.ifm_index == mib[5] else { return nil }
      return Traffic(down: Int64(msg.ifm_data.ifi_ibytes), up: Int64(msg.ifm_data.ifi_obytes))
    }
  }
}
struct Meter {
  let port: Int
  let secret = UUID().uuidString
  var config: JSON { ["external_controller": "127.0.0.1:\(port)", "secret": secret] }
  func read() async -> Traffic? {
    let cfg = URLSessionConfiguration.ephemeral
    cfg.connectionProxyDictionary = [
      "HTTPEnable": false, "HTTPSEnable": false, "SOCKSEnable": false,
    ]
    let session = URLSession(configuration: cfg, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    var req = URLRequest(
      url: URL(string: "http://127.0.0.1:\(port)/connections")!, timeoutInterval: 2)
    req.setValue("Bearer " + secret, forHTTPHeaderField: "Authorization")
    guard let (data, _) = try? await session.data(for: req),
      let obj = try? JSONSerialization.jsonObject(with: data) as? JSON,
      let down = obj["downloadTotal"] as? Int64, let up = obj["uploadTotal"] as? Int64
    else { return nil }
    return Traffic(down: down, up: up)
  }
}
final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}
func accepts(_ port: Int) -> Bool {
  let fd = socket(AF_INET, SOCK_STREAM, 0)
  guard fd >= 0 else { return false }
  defer { close(fd) }
  var a = sockaddr_in()
  a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
  a.sin_family = sa_family_t(AF_INET)
  a.sin_port = UInt16(port).bigEndian
  a.sin_addr.s_addr = inet_addr("127.0.0.1")
  return withUnsafeMutablePointer(to: &a) { ptr in
    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
      Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
    }
  }
}
enum Insight {
  static func resolve(_ host: String) -> String? {
    guard !host.utf8.contains(0), !host.isEmpty else { return nil }
    if Endpoint.family(host) != nil { return host }
    var info: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(host, nil, nil, &info) == 0, let info else { return nil }
    defer { freeaddrinfo(info) }
    var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    guard
      getnameinfo(
        info.pointee.ai_addr, info.pointee.ai_addrlen, &buf, socklen_t(buf.count), nil, 0,
        NI_NUMERICHOST) == 0
    else { return nil }
    let result = String(cString: buf)
    return Endpoint.family(result) == nil ? nil : result
  }
  static func run(_ exe: String, _ args: [String], input: Data? = nil) -> Data? {
    let p = Process()
    let out = Pipe()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    p.environment = ["LC_ALL": "C", "PATH": "/usr/bin:/bin:/sbin"]
    let pipe = Pipe()
    p.standardInput = pipe
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    if let input { try? pipe.fileHandleForWriting.write(contentsOf: input) }
    try? pipe.fileHandleForWriting.close()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return p.terminationStatus == 0 ? data : nil
  }
  static func unique(_ servers: [Server]) -> [Server] {
    var seen = Set<String>()
    return servers.filter { seen.insert($0.id).inserted }
  }
  static func milliseconds(_ output: Data) -> Int? {
    let parts = String(decoding: output, as: UTF8.self).split(whereSeparator: { $0.isWhitespace })
    guard parts.count == 2, parts[0] == "204", let time = Double(parts[1]), time > 0, time <= 9
    else { return nil }
    return Int((time * 1000).rounded())
  }
  // Start only the SOCKS backend. Never change the system proxy or active tunnel.
  static func withProxy<T>(_ server: Server, active: Int?, body: (Int) -> T?) -> T? {
    var worker: Process?
    defer {
      if let worker {
        if worker.isRunning { worker.terminate() }
        worker.waitUntilExit()
      }
    }
    do {
      let port: Int
      if let active {
        port = active
      } else {
        guard !Shield.armed else { return nil }
        port = try Engine.localPort(0)
        let config = try server.backend(port: port)
        let process = try Engine.worker(Engine.backendName(server), config, owner: getpid())
        worker = process
        for _ in 0..<80 {
          guard process.isRunning else { return nil }
          if accepts(port) { break }
          Thread.sleep(forTimeInterval: 0.025)
        }
        guard process.isRunning, accepts(port) else { return nil }
      }
      let result = body(port)
      return worker?.isRunning == false ? nil : result
    } catch { return nil }
  }
  static let healthURLs = [
    URL(string: "https://www.gstatic.com/generate_204")!,
    URL(string: "https://cp.cloudflare.com/generate_204")!,
  ]
  static func latency(_ server: Server, active: Int?, allowFallback: Bool = false) -> Int? {
    withProxy(server, active: active) { port in
      for url in healthURLs.prefix(allowFallback ? 2 : 1) {
        if Task.isCancelled { return nil }
        if let ms = timeRequest(port, url: url, timeout: 8) { return ms }
      }
      return nil
    }
  }
  static func timeRequest(_ port: Int, url: URL, timeout: Int) -> Int? {
    let args = [
      "-q", "-fsS", "--max-time", String(timeout), "--connect-timeout", String(min(6, timeout)),
      "--socks5-hostname", "127.0.0.1:\(port)", "--noproxy", "", "--output", "/dev/null",
      "--write-out", "%{http_code} %{time_starttransfer}", url.absoluteString,
    ]
    if let output = run("/usr/bin/curl", args), let ms = milliseconds(output) { return ms }
    return nil
  }
  static func lookup(_ url: String, via port: Int?) -> Data? {
    var args = ["-q", "-fsS", "--max-time", "8", "--max-filesize", "65536"]
    if let port { args += ["--socks5-hostname", "127.0.0.1:\(port)"] }
    return run("/usr/bin/curl", args + [url])
  }
  static func exitIP(_ port: Int) -> String? {
    guard let data = lookup("https://api64.ipify.org", via: port),
      let ip = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
      !ip.utf8.contains(0), Endpoint.family(ip) != nil
    else { return nil }
    return ip
  }
  static func report(_ ip: String) -> URL? {
    guard !ip.utf8.contains(0), Endpoint.family(ip) != nil, Country.code(ip) != nil else {
      return nil
    }
    return URL(string: "https://ping0.cc/ip/" + ip)
  }
  static func validKey(_ key: String) -> Bool {
    (16...128).contains(key.utf8.count)
      && key.utf8.allSatisfy {
        (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
          || $0 == 95
      }
  }
  static func score(_ data: Data, ip: String) -> Int? {
    guard let obj = try? JSONSerialization.jsonObject(with: data) as? JSON,
      let addr = obj["ip"] as? String, addr == ip,
      let number = obj["iprisk"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
      let risk = Int(number.stringValue), (0...100).contains(risk)
    else { return nil }
    return risk
  }
  static func freeScore(_ data: Data, ip: String) -> Int? {
    guard let obj = try? JSONSerialization.jsonObject(with: data) as? JSON,
      let status = obj["status"] as? String, ["ok", "warning", "warn"].contains(status),
      let entry = obj[ip] as? JSON
    else { return nil }
    let raw = entry["risk"]
    if let number = raw as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
    guard let value = (raw as? NSNumber)?.stringValue ?? raw as? String,
      let score = Int(value), (0...100).contains(score)
    else { return nil }
    return score
  }
  static func freeRisk(_ ip: String, via port: Int?) -> Int? {
    guard report(ip) != nil,
      let data = lookup("https://proxycheck.io/v2/" + ip + "?risk=1&vpn=1", via: port)
    else { return nil }
    return freeScore(data, ip: ip)
  }
  static func risk(_ ip: String, key: String, via port: Int?) -> Int? {
    guard report(ip) != nil, validKey(key) else { return nil }
    // Avoid placing the API key in process arguments or writing it to a file.
    let config = "url = \"https://ping0.cc/apiloc/apikey(\(key))/ip(\(ip))\"\n"
    var args = ["-q", "-fsS", "--max-time", "8", "--max-filesize", "65536", "--config", "-"]
    if let port { args += ["--socks5-hostname", "127.0.0.1:\(port)"] }
    guard let data = run("/usr/bin/curl", args, input: Data(config.utf8)) else { return nil }
    return score(data, ip: ip)
  }
}

actor FreeChecks {
  static let shared = FreeChecks()
  private var cache: [String: (Date, Int)] = [:]
  private var running: [String: Task<Int?, Never>] = [:]
  func check(_ ip: String, port: Int?) async -> Int? {
    if let (expiry, value) = cache[ip], expiry > Date() { return value }
    if let pending = running[ip] { return await pending.value }
    let task = Task.detached(priority: .utility) { Insight.freeRisk(ip, via: port) }
    running[ip] = task
    defer { running[ip] = nil }
    let value = await task.value
    if let value {
      cache = cache.filter { $0.value.0 > Date() }
      cache[ip] = (Date().addingTimeInterval(600), value)
    }
    return value
  }
}

// One loopback listener per profile, with an explicit one-to-one outbound rule.
// Sharing only engine startup keeps the timed HTTPS request specific to each server.
enum BatchPing {
  static func configuration(_ servers: [Server], ports: [Int]) throws -> Data {
    guard let first = servers.first, servers.count == ports.count,
      Set(ports).count == ports.count, servers.allSatisfy({ $0.core == first.core })
    else { throw Problem("Invalid server configuration.") }
    let xray = first.core == "xray"
    var inputs = [JSON]()
    var outputs = [JSON]()
    var rules = [JSON]()
    for (index, node) in servers.enumerated() {
      let input = "in-\(index)"
      let output = "out-\(index)"
      guard var out = try JSONSerialization.jsonObject(with: node.config) as? JSON else {
        throw Problem("Invalid server configuration.")
      }
      out["tag"] = output
      outputs.append(out)
      if xray {
        inputs.append([
          "tag": input, "listen": "127.0.0.1", "port": ports[index],
          "protocol": "socks", "settings": ["auth": "noauth", "udp": false] as JSON,
        ])
        rules.append(["type": "field", "inboundTag": [input], "outboundTag": output])
      } else {
        inputs.append([
          "tag": input, "listen": "127.0.0.1", "listen_port": ports[index],
          "type": "socks",
        ])
        rules.append(["inbound": [input], "outbound": output])
      }
    }
    return try encodeJSON(
      [
        "log": [xray ? "loglevel" : "level": "error"],
        "inbounds": inputs, "outbounds": outputs, xray ? "routing" : "route": ["rules": rules],
      ] as JSON)
  }

  typealias Report = @MainActor (String, Int?) -> Void

  static func run(_ nodes: [Server], activeID: String?, activePort: Int?, report: @escaping Report)
    async
  {
    var chunks = [[Server]]()
    for core in ["xray", "sing-box"] {
      let pool = nodes.filter { $0.core == core && (activePort == nil || $0.id != activeID) }
      for start in stride(from: 0, to: pool.count, by: 48) {
        chunks.append(Array(pool[start...].prefix(48)))
      }
    }
    await withTaskGroup(of: Void.self) { tasks in
      if let activePort, let activeID, nodes.contains(where: { $0.id == activeID }) {
        tasks.addTask { await measure(activeID, port: activePort, report: report) }
      }
      for lane in 0..<min(2, chunks.count) {
        let work = stride(from: lane, to: chunks.count, by: 2).map { chunks[$0] }
        tasks.addTask {
          for chunk in work {
            guard !Task.isCancelled else { return }
            await test(chunk, report: report)
          }
        }
      }
    }
  }

  private static func test(_ nodes: [Server], report: @escaping Report) async {
    guard !Task.isCancelled, !Shield.armed else { return }
    var worker: Process?
    defer {
      if let worker, worker.isRunning { worker.terminate() }
    }
    do {
      var ports = [Int]()
      while ports.count < nodes.count {
        let port = try Engine.localPort(0)
        if !ports.contains(port) { ports.append(port) }
      }
      let config = try configuration(nodes, ports: ports)
      let process = try Engine.worker(Engine.backendName(nodes[0]), config, owner: getpid())
      worker = process
      for _ in 0..<100 {
        if !process.isRunning || accepts(ports[0]) { break }
        try await Task.sleep(for: .milliseconds(15))
      }
      guard process.isRunning, ports.allSatisfy(accepts) else {
        throw Problem("Invalid server configuration.")
      }
      await withTaskGroup(of: Void.self) { tasks in
        for (index, node) in nodes.enumerated() {
          if index >= 12 { await tasks.next() }
          guard !Task.isCancelled, !Shield.armed else { break }
          let port = ports[index]
          tasks.addTask { await measure(node.id, port: port, report: report) }
        }
      }
    } catch {
      guard !Task.isCancelled else { return }
      if let worker, worker.isRunning { worker.terminate() }
      worker = nil
      // Isolate a rejected profile without losing its valid neighbors.
      if nodes.count == 1 {
        await report(nodes[0].id, nil)
        return
      }
      let middle = nodes.count / 2
      await test(Array(nodes[..<middle]), report: report)
      await test(Array(nodes[middle...]), report: report)
    }
  }

  private static func measure(_ id: String, port: Int, report: @escaping Report) async {
    guard !Task.isCancelled, !Shield.armed else { return }
    // Keep blocking process I/O off Swift's cooperative executor.
    let ms: Int? = await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        continuation.resume(
          returning: Insight.timeRequest(port, url: Insight.healthURLs[0], timeout: 3))
      }
    }
    if !Task.isCancelled { await report(id, ms) }
  }
}
