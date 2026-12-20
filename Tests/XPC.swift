import Foundation
import XPC

@main struct Probe {
  static func main() {
    guard getuid() != 0, CommandLine.arguments.count == 2 else { exit(1) }
    let hash = CommandLine.arguments[1]
    let wrong = String(repeating: "0", count: 40)
    func verify(_ clientHash: String, _ serviceHash: String, _ uid: uid_t, _ expected: Int32) {
      let listener = xpc_connection_create(nil, nil)
      let endpoint = xpc_endpoint_create(listener)
      Daemon.listen(listener, uid: uid, hash: clientHash)
      let client = xpc_connection_create_from_endpoint(endpoint)
      let box = DispatchSemaphore(value: 0)
      sendTunnelMessage(Data("invalid".utf8), to: client, hash: serviceHash) { code in
        guard code == expected else {
          print("Unexpected status", code, expected)
          exit(4)
        }
        box.signal()
      }
      guard box.wait(timeout: .now() + 5) == .success else { exit(5) }
      xpc_connection_cancel(listener)
    }
    verify(hash, hash, getuid(), 67)
    verify(wrong, hash, getuid(), 70)
    verify(hash, wrong, getuid(), 70)
    verify(hash, hash, getuid() + 1, 64)
    print(
      "IPC passed: matching builds reached decoder, mismatched client/service and other UID denied")
  }
}
