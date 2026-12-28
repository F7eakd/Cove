import Darwin
import Foundation

struct SpeedResult {
  var down: Double?
  var up: Double?
  var usedFallback = false
  var latency: Int?
}

enum SpeedPhase: String {
  case preparing = "Preparing…"
  case download = "Downloading…"
  case upload = "Uploading…"
  case stopping = "Stopping"
}

// A single, user-initiated test. This object owns only its curl subprocess.
// The upstream worker belongs to the session or Insight.withProxy.
final class SpeedTest: @unchecked Sendable {
  enum Provider {
    case cloudflare, libreSpeed
  }
  enum Direction: CaseIterable {
    case download, upload
    var bytes: Int { self == .download ? 10_000_000 : 3_000_000 }
    var url: String {
      "https://speed.cloudflare.com/" + (self == .download ? "__down?bytes=\(bytes)" : "__up")
    }
    func size(_ provider: Provider) -> Int {
      self == .download && provider == .libreSpeed ? 10 * 1024 * 1024 : bytes
    }
    func arguments(_ port: Int, provider: Provider = .cloudflare) -> [String] {
      let count = self == .download ? "size_download" : "size_upload"
      var args = [
        "-q", "--silent", "--fail", "--max-time", "25", "--connect-timeout", "7",
        "--socks5-hostname", "127.0.0.1:\(port)", "--noproxy", "", "--proto", "=https",
        "--header", "Cache-Control: no-cache", "--header", "Accept-Encoding: identity",
        "--output", "/dev/null", "--max-filesize",
        String(self == .download ? size(provider) : 65536),
        "--write-out", "%{http_code} %{\(count)} %{time_pretransfer} %{time_total}",
      ]
      if self == .upload {
        args += [
          "--header", "Expect:", "--header", "Content-Type: application/octet-stream",
          "--data-binary", "@-",
        ]
      }
      if provider == .libreSpeed {
        let path = self == .download ? "garbage.php?ckSize=10" : "empty.php"
        return args + ["https://ams.speedtest.clouvider.net/backend/" + path]
      }
      return args + [url]
    }
    // Application throughput, including request/response delay after proxy and TLS setup.
    func rate(_ output: Data, provider: Provider = .cloudflare) -> Double? {
      let expected = size(provider)
      let fields = String(decoding: output, as: UTF8.self).split(whereSeparator: { $0.isWhitespace }
      )
      guard fields.count == 4, let code = Int(fields[0]), (200...299).contains(code),
        Int(fields[1]) == expected, let start = Double(fields[2]), let end = Double(fields[3]),
        start >= 0, end > start, end <= 26
      else { return nil }
      let value = Double(expected) * 8 / 1_000_000 / (end - start)
      return value.isFinite ? value : nil
    }
  }

  private let probe: (Int, URL, Int) -> Int?
  init(probe: @escaping (Int, URL, Int) -> Int? = Insight.timeRequest) {
    self.probe = probe
  }
  private let lock = NSLock()
  private var stopped = false
  private var current: Process?
  var cancelled: Bool { lock.withLock { stopped } }
  func cancel() {
    lock.withLock {
      stopped = true
      if let current, current.isRunning { current.terminate() }
    }
  }
  func measure(_ direction: Direction, port: Int, provider: Provider = .cloudflare) -> Double? {
    guard !cancelled, (1...65535).contains(port) else { return nil }
    let process = Process()
    let output = Pipe()
    let input = Pipe()
    #if COVE_CHECKS
      process.executableURL = URL(fileURLWithPath: "Tests/TransferFixture.sh")
    #else
      process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
    #endif
    process.arguments = direction.arguments(port, provider: provider)
    process.environment = ["LC_ALL": "C", "PATH": "/usr/bin:/bin"]
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    let writer = input.fileHandleForWriting
    guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { return nil }
    guard
      lock.withLock({
        guard !stopped, current == nil else { return false }
        do {
          try process.run()
          current = process
          return true
        } catch { return false }
      })
    else { return nil }
    defer { lock.withLock { current = nil } }
    var complete = true
    if direction == .upload {
      var payload = Data(count: direction.bytes)
      payload.withUnsafeMutableBytes { raw in arc4random_buf(raw.baseAddress!, raw.count) }
      do { try writer.write(contentsOf: payload) } catch { complete = false }
    }
    try? writer.close()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard complete, !cancelled, process.terminationStatus == 0 else { return nil }
    return direction.rate(data, provider: provider)
  }
  func run(
    _ server: Server, active: Int?, verify: Bool = false,
    phase: @escaping @Sendable (SpeedPhase, Double?) -> Void
  )
    -> SpeedResult
  {
    guard !cancelled else { return SpeedResult() }
    return Insight.withProxy(server, active: active) { port in
      guard !self.cancelled else { return nil }
      var latency: Int?
      if verify {
        for url in Insight.healthURLs {
          guard !self.cancelled else { return nil }
          latency = self.probe(port, url, 3)
          if latency != nil { break }
        }
        guard latency != nil, !self.cancelled else { return nil }
      }
      phase(.download, nil)
      var provider = Provider.cloudflare
      var down = self.measure(.download, port: port)
      if down == nil && !self.cancelled {
        provider = .libreSpeed
        down = self.measure(.download, port: port, provider: provider)
      }
      guard !self.cancelled else { return nil }
      phase(.upload, down)
      var up = self.measure(.upload, port: port, provider: provider)
      if up == nil && provider == .cloudflare && !self.cancelled {
        provider = .libreSpeed
        up = self.measure(.upload, port: port, provider: provider)
      }
      return SpeedResult(
        down: down, up: up, usedFallback: provider == .libreSpeed, latency: latency)
    } ?? SpeedResult()
  }
}
