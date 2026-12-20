import CryptoKit
import Darwin
import Foundation

enum Engine {
  static var resources: URL { Bundle.main.resourceURL ?? Bundle.main.bundleURL }
  static func binary(_ name: String) -> URL { resources.appendingPathComponent(name) }
  static func backendName(_ server: Server) -> String {
    server.core == "xray" ? "cove-xray" : "cove-node"
  }
  static func arguments(_ name: String, _ check: Bool) -> [String] {
    if name == "cove-xray" {
      return ["run"] + (check ? ["-test"] : []) + ["-format", "json", "-c", "stdin:"]
    }
    return [check ? "check" : "run", "-c", "stdin"]
  }
  static func invoke(_ url: URL, _ args: [String], _ data: Data) throws -> Process {
    let p = Process()
    let input = Pipe()
    p.executableURL = url
    p.arguments = args
    p.environment = [
      "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "XRAY_LOCATION_ASSET": resources.path,
      "HOME": NSHomeDirectory(),
    ]
    p.currentDirectoryURL = resources
    p.standardInput = input
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try p.run()
    do {
      try input.fileHandleForWriting.write(contentsOf: data)
      try input.fileHandleForWriting.close()
    } catch {
      if p.isRunning { p.terminate() }
      throw Problem("The network engine closed during setup.")
    }
    return p
  }
  static func check(_ name: String, _ data: Data) throws {
    let p = try invoke(binary(name), arguments(name, true), data)
    p.waitUntilExit()
    guard p.terminationStatus == 0 else {
      throw Problem(
        name == "router"
          ? "The routing engine rejected these rules. Check the addresses and app paths."
          : "The engine rejected this profile. Check the link, credentials and transport.")
    }
  }
  static func localPort(_ requested: Int) throws -> Int {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { throw Problem("Socket access unavailable.") }
    defer { close(fd) }
    var a = sockaddr_in()
    a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    a.sin_family = sa_family_t(AF_INET)
    a.sin_port = UInt16(requested).bigEndian
    a.sin_addr.s_addr = inet_addr("127.0.0.1")
    var len = socklen_t(MemoryLayout<sockaddr_in>.size)
    let ok = withUnsafeMutablePointer(to: &a) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(fd, $0, len) == 0 && getsockname(fd, $0, &len) == 0
      }
    }
    guard ok else {
      throw Problem(
        "Local port \(requested) is unavailable. Choose a different port or stop the other proxy.")
    }
    return Int(a.sin_port.bigEndian)
  }
  static func worker(_ name: String, _ data: Data, owner: Int32) throws -> Process {
    try invoke(binary("watch"), [String(owner), binary(name).path] + arguments(name, false), data)
  }
  static func shellQuote(_ text: String) -> String {
    "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }
  static func authorize(_ script: String) throws -> Process {
    let escaped = script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(
      of: "\"", with: "\\\"")
    let source = "do shell script \"" + escaped + "\" with administrator privileges"
    return try invoke(URL(fileURLWithPath: "/usr/bin/osascript"), ["-"], Data(source.utf8))
  }
}
