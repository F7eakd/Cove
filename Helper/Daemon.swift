import Darwin
import Foundation
import XPC

struct Meter { var config: JSON { [:] } }
private let jobs = DispatchQueue(label: "local.cove.network.tunnel.jobs")
private let gate = NSLock()
private var active = false
private var lastUse = DispatchTime.now()

private func run(_ path: String, _ args: [String], _ data: Data) throws -> Int32 {
  let process = Process()
  let input = Pipe()
  process.executableURL = URL(fileURLWithPath: path)
  process.arguments = args
  process.environment = [
    "HOME": "/var/root", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C",
  ]
  process.currentDirectoryURL = URL(fileURLWithPath: tunnelDirectory)
  process.standardInput = input
  process.standardOutput = FileHandle.nullDevice
  process.standardError = FileHandle.nullDevice
  try process.run()
  do {
    try input.fileHandleForWriting.write(contentsOf: data)
    try input.fileHandleForWriting.close()
  } catch {
    process.terminate()
    process.waitUntilExit()
    throw error
  }
  process.waitUntilExit()
  return process.terminationStatus
}
private func firewall(_ script: String) throws -> Int32 {
  try run("/bin/sh", ["-s"], Data(("set -eu\numask 077\n" + script + "\n").utf8))
}
private func runRequest(_ message: Data) throws -> Int32 {
  let request = try TunnelRequest.decode(message)
  switch request {
  case .unlock:
    return try firewall(Shield.unlock)
  case .connect(_, _, let pid, let endpoint):
    let config = try request.configuration()
    guard kill(pid, 0) == 0, endpoint != nil || !Shield.armed else { return 65 }
    defer { if endpoint != nil && Shield.armed { _ = try? firewall(Shield.seal) } }
    if let endpoint {
      guard try firewall(Shield.install(endpoint)) == 0 else { return 66 }
    }
    return try run(
      tunnelDirectory + "/watch", [String(pid), tunnelDirectory + "/router", "run", "-c", "stdin"],
      config)
  }
}

enum Daemon {
  static func listen(_ listener: xpc_connection_t, uid: uid_t, hash: String) {
    guard requireBuild(listener, hash: hash) else { exit(65) }
    xpc_connection_set_event_handler(listener) { peer in
      guard xpc_get_type(peer) == XPC_TYPE_CONNECTION else { return }
      xpc_connection_set_event_handler(peer) { message in
        guard xpc_get_type(message) == XPC_TYPE_DICTIONARY,
          let reply = xpc_dictionary_create_reply(message)
        else { return }
        let respond: (Int32) -> Void = { status in
          xpc_dictionary_set_int64(reply, "status", Int64(status))
          xpc_connection_send_message(peer, reply)
        }
        var size = 0
        guard xpc_connection_get_euid(peer) == uid,
          let ptr = xpc_dictionary_get_data(message, "request", &size), size > 0, size <= 512 * 1024
        else {
          respond(64)
          return
        }
        execute(Data(bytes: ptr, count: size), reply: respond)
      }
      xpc_connection_resume(peer)
    }
    xpc_connection_resume(listener)
  }
  static func execute(_ message: Data, reply: @escaping (Int32) -> Void) {
    guard message.count <= 512 * 1024,
      gate.withLock({
        if active { return false }
        active = true
        return true
      })
    else {
      reply(64)
      return
    }
    jobs.async {
      let result = (try? runRequest(message)) ?? 67
      gate.withLock {
        active = false
        lastUse = .now()
      }
      Daemon.idleExit()
      reply(result)
    }
  }
  // No polling while a tunnel is running.
  static func idleExit() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
      gate.lock()
      if !active
        && DispatchTime.now().uptimeNanoseconds - lastUse.uptimeNanoseconds >= 29_000_000_000
      {
        exit(0)
      }
      gate.unlock()

    }
  }
}
#if !COVE_TEST
  @main struct Service {
    static func main() {
      let args = CommandLine.arguments
      guard geteuid() == 0, args.count == 3, let uid = uid_t(args[1]), uid > 0,
        args[2].count == 40, args[2].allSatisfy({ $0.isHexDigit })
      else { exit(64) }
      _ = umask(0o077)
      signal(SIGPIPE, SIG_IGN)
      let listener = xpc_connection_create_mach_service(
        tunnelLabel, nil, UInt64(XPC_CONNECTION_MACH_SERVICE_LISTENER))
      Daemon.listen(listener, uid: uid, hash: args[2])
      Daemon.idleExit()
      withExtendedLifetime(listener) { dispatchMain() }
    }
  }
#endif
