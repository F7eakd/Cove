import Foundation
import XPC

let tunnelLabel = "local.cove.network.tunnel"
let tunnelDirectory = "/Library/PrivilegedHelperTools/" + tunnelLabel
let tunnelPlist = "/Library/LaunchDaemons/" + tunnelLabel + ".plist"

// Enforce the hash on every incoming XPC message, including replies.
func requireBuild(_ connection: xpc_connection_t, hash: String) -> Bool {
  guard hash.utf8.count == 40, hash.allSatisfy({ $0.isHexDigit }) else { return false }
  if #available(macOS 14.4, *) {
    let requirement = xpc_dictionary_create_empty()
    let bytes = stride(from: 0, to: 40, by: 2).compactMap {
      UInt8(hash.dropFirst($0).prefix(2), radix: 16)
    }
    guard bytes.count == 20 else { return false }
    xpc_dictionary_set_data(requirement, "cdhash", bytes, bytes.count)
    return xpc_connection_set_peer_lightweight_code_requirement(connection, requirement) == 0
  }
  return xpc_connection_set_peer_code_signing_requirement(connection, "cdhash H\"" + hash + "\"")
    == 0
}

func sendTunnelMessage(
  _ data: Data, to connection: xpc_connection_t, hash: String, completion: @escaping (Int32) -> Void
) {
  guard !data.isEmpty, data.count <= 512 * 1024, requireBuild(connection, hash: hash) else {
    completion(70)
    return
  }
  xpc_connection_set_event_handler(connection) { _ in }
  xpc_connection_resume(connection)
  let message = xpc_dictionary_create_empty()
  data.withUnsafeBytes { buf in
    xpc_dictionary_set_data(message, "request", buf.baseAddress!, data.count)
  }
  xpc_connection_send_message_with_reply(connection, message, nil) { reply in
    defer { xpc_connection_cancel(connection) }
    guard xpc_get_type(reply) == XPC_TYPE_DICTIONARY,
      let value = xpc_dictionary_get_value(reply, "status"), xpc_get_type(value) == XPC_TYPE_INT64,
      let status = Int32(exactly: xpc_int64_get_value(value))
    else {
      completion(70)
      return
    }
    completion(status)
  }
}

// No command strings, raw router JSON, credentials or binary paths cross this boundary.
enum TunnelRequest: Codable {
  case connect(Rules, Int, Int32, Endpoint?)
  case unlock

  static func decode(_ data: Data) throws -> Self {
    guard data.count <= 512 * 1024 else { throw Problem("Invalid tunnel request.") }
    return try JSONDecoder().decode(Self.self, from: data)
  }

  func configuration() throws -> Data {
    let bad = Problem("Invalid tunnel request.")
    guard case .connect(let rules, let port, let pid, let ep) = self, rules.mode == .tunnel,
      (1024...65535).contains(port), pid > 1, rules.locked == (ep != nil),
      rules.domains.utf8.count <= 128 * 1024,
      rules.apps.allSatisfy({
        $0.hasPrefix("/") && $0.hasSuffix(".app") && !$0.utf8.contains(0) && $0.utf8.count <= 4096
      })
    else { throw bad }
    if let ep {
      guard !ep.ip.utf8.contains(0), ep.ip.utf8.count <= 45, Endpoint.family(ep.ip) != nil,
        (1...65535).contains(ep.port), ep.port != 53, ep.port != 853
      else { throw bad }
    }
    return try rules.router(upstream: port, shield: ep)
  }
}
