import Foundation
import Network

// A single ephemeral client per connection. Never allow a failed SOCKS
// connection to fall back to the system route.
final class HealthProbe {
  private let session: URLSession
  private let path = NWPathMonitor()
  var online: Bool { path.currentPath.status != .unsatisfied }
  static func configuration(_ port: UInt16) -> URLSessionConfiguration {
    let config = URLSessionConfiguration.ephemeral
    var proxy = ProxyConfiguration(
      socksv5Proxy: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!))
    proxy.allowFailover = false
    config.proxyConfigurations = [proxy]
    config.urlCache = nil
    config.httpShouldSetCookies = false
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.timeoutIntervalForRequest = 6
    config.timeoutIntervalForResource = 8
    config.waitsForConnectivity = false
    return config
  }
  init(_ port: UInt16) {
    session = URLSession(
      configuration: Self.configuration(port), delegate: NoRedirect(), delegateQueue: nil)
    path.pathUpdateHandler = { _ in }
    path.start(queue: DispatchQueue.global(qos: .utility))
  }
  func close() {
    path.cancel()
    session.invalidateAndCancel()
  }
  func responds() async -> Bool {
    for url in Insight.healthURLs {
      guard !Task.isCancelled, online else { return false }
      do {
        let (_, reply) = try await session.bytes(from: url)
        if (reply as? HTTPURLResponse)?.statusCode == 204 { return true }
      } catch {}
      if url == Insight.healthURLs.first {
        do { try await Task.sleep(for: .seconds(3)) } catch { return false }
      }
    }
    return false
  }
}
