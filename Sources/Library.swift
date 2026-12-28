import CryptoKit
import Foundation
import Security

struct ServerSection: Identifiable {
  let group: Group?
  let nodes: [Server]
  var id: String { group?.id.uuidString ?? "favorites" }
  var title: String { group?.title ?? L("Favorites") }
}

struct Library: Codable {
  // Optional fields keep pre-favorites profile libraries readable.
  var favoriteIDs: Set<String>?
  var collapsedSections: Set<String>?
  var sections: [ServerSection] {
    guard let ids = favoriteIDs, !ids.isEmpty else {
      return groups.map { ServerSection(group: $0, nodes: $0.servers) }
    }
    var added = Set<String>()
    var favorites = [Server]()
    var list = [ServerSection]()
    for group in groups {
      var rest = [Server]()
      for node in group.servers {
        let id = node.id
        if ids.contains(id) {
          if added.insert(id).inserted { favorites.append(node) }
        } else {
          rest.append(node)
        }
      }
      list.append(ServerSection(group: group, nodes: rest))
    }
    if !favorites.isEmpty { list.insert(ServerSection(group: nil, nodes: favorites), at: 0) }
    return list
  }
  mutating func toggleFavorite(_ id: String) {
    var ids = favoriteIDs ?? []
    if !ids.insert(id).inserted { ids.remove(id) } else { collapsedSections?.remove("favorites") }
    favoriteIDs = ids
  }
  mutating func toggleSection(_ id: String) {
    var ids = collapsedSections ?? []
    if !ids.insert(id).inserted { ids.remove(id) }
    collapsedSections = ids
  }
  mutating func prunePreferences() {
    if let ids = favoriteIDs, !ids.isEmpty {
      favoriteIDs = ids.intersection(groups.flatMap { $0.servers.map(\.id) })
    }
    collapsedSections = collapsedSections?.intersection(
      groups.map { $0.id.uuidString } + ["favorites"])
  }
  mutating func refresh(_ replacement: Group, at index: Int) {
    let old = groups[index]
    var update = replacement
    update.id = old.id
    // Follow a rotated credential only if the endpoint is unambiguous in both lists.
    if var ids = favoriteIDs, !ids.isEmpty {
      let current = Set(update.servers.map(\.id))
      let key: (Server) -> [String] = { [$0.kind, $0.host.lowercased(), $0.title] }
      let before = Dictionary(grouping: old.servers, by: key)
      let after = Dictionary(grouping: update.servers, by: key)
      for node in old.servers where ids.contains(node.id) && !current.contains(node.id) {
        let match = key(node)
        if before[match]?.count == 1, let choices = after[match], choices.count == 1 {
          ids.insert(choices[0].id)
        }
      }
      favoriteIDs = ids
    }
    groups[index] = update
    prunePreferences()
  }
  var groups: [Group] = []
  var selected: String?
  var selectedGroupID: UUID?
  var selectedGroup: Group? {
    guard let selected else { return nil }
    if let chosen = groups.first(where: { $0.id == selectedGroupID }),
      chosen.servers.contains(where: { $0.id == selected })
    {
      return chosen
    }
    return groups.first { $0.servers.contains { $0.id == selected } }
  }
  mutating func select(_ node: Server, in group: Group? = nil) {
    selected = node.id
    if let group { selectedGroupID = group.id }
    selectedGroupID = selectedGroup?.id
  }
  mutating func removeGroup(_ id: UUID) {
    let current = selectedGroup?.id
    groups.removeAll { $0.id == id }
    prunePreferences()
    if server == nil {
      selected = groups.lazy.compactMap { $0.servers.first?.id }.first
    }
    if selectedGroupID == id || current == id || selectedGroupID == nil {
      selectedGroupID = selectedGroup?.id
    }
  }
  var ping0Key: String?
  var rules = Rules()
  var subscriptions: [Group] { groups.filter { $0.source != nil } }
  var currentPlan: Group? {
    guard let selected else { return nil }
    if let group = selectedGroup, group.source != nil { return group }
    return subscriptions.first { $0.servers.contains { $0.id == selected } }
  }
  var server: Server? {
    guard let selected else { return nil }
    return selectedGroup?.servers.first { $0.id == selected }
  }
}
enum Vault {
  // The library is already decrypted for this session. Keep the key in process
  // memory only, and never cache a failed read or a failed Keychain insertion.
  private static var sessionKey: SymmetricKey?

  static let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
    "Library/Application Support/Cove")
  static let file = directory.appendingPathComponent("profiles.enc")
  private static func key(create: Bool) throws -> SymmetricKey {
    if let sessionKey { return sessionKey }
    let attributes: JSON = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "local.cove.network",
      kSecAttrAccount as String: "Profile encryption",
    ]
    var query = attributes
    query[kSecReturnData as String] = true
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecSuccess, let d = item as? Data, d.count == 32 {
      let key = SymmetricKey(data: d)
      sessionKey = key
      return key
    }
    let failure = Problem("Unlock your login keychain to access Cove profiles.")
    guard status == errSecItemNotFound && create else { throw failure }
    let key = SymmetricKey(size: .bits256)
    var addition = attributes
    addition[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
    addition[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    guard SecItemAdd(addition as CFDictionary, nil) == errSecSuccess else { throw failure }
    sessionKey = key
    return key
  }
  static func read() throws -> Library {
    if !FileManager.default.fileExists(atPath: file.path) { return Library() }
    let encrypted = try AES.GCM.SealedBox(combined: Data(contentsOf: file))
    let plain = try AES.GCM.open(encrypted, using: key(create: false))
    return try JSONDecoder().decode(Library.self, from: plain)
  }
  static func save(_ lib: Library) throws {
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let sealed = try AES.GCM.seal(
      JSONEncoder().encode(lib),
      using: key(create: !FileManager.default.fileExists(atPath: file.path)))
    guard let data = sealed.combined else { throw Problem("Profile encryption failed.") }
    try data.write(to: file, options: .atomic)
  }
}
extension Array where Element == Server {
  func fastestFirst(_ latency: (String) -> Int?) -> [Server] {
    // Compute each profile digest once. Stable sorting preserves ties and failed probes.
    map { ($0, latency($0.id) ?? Int.max) }.sorted { $0.1 < $1.1 }.map { $0.0 }
  }
}

enum ImportMode: CaseIterable {
  case automatic, subscription, configuration

  func isSubscription(_ input: String) -> Bool {
    if self != .automatic { return self == .subscription }
    let source = Importer.unwrap(input)
    guard source.lowercased().hasPrefix("https://"),
      !source.contains(where: { $0.isNewline })
    else { return false }
    // A bare host:port or credentials indicate a proxy. Happ wrappers indicate a feed.
    if input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("happ://") {
      return true
    }
    guard let parts = URLComponents(string: source) else { return true }
    let bare = (parts.path.isEmpty || parts.path == "/") && parts.query == nil
    return !(bare && (parts.port != nil || parts.user != nil))
  }
}

enum Subscription {
  static func metadata(_ response: HTTPURLResponse) -> PlanUsage? {
    PlanUsage(response.value(forHTTPHeaderField: "subscription-userinfo"))
  }

  static func open(_ url: URL) async throws -> (URLSession, URLSession.AsyncBytes, HTTPURLResponse)
  {
    guard url.scheme?.lowercased() == "https" else { throw Problem("Invalid profile structure.") }
    let session = URLSession(configuration: .ephemeral, delegate: HTTPSOnly(), delegateQueue: nil)
    do {
      let (bytes, response) = try await session.bytes(for: Subscription.request(url))
      if let http = response as? HTTPURLResponse {
        if http.value(forHTTPHeaderField: "x-hwid-limit") == "true" {
          throw Problem(
            "The provider reports a device limit. Check registered devices in your subscription account."
          )
        }
        if [401, 403].contains(http.statusCode) {
          throw Problem(
            "Provider denied access (HTTP \(http.statusCode)). Check the link, device allowance or request an Xray export."
          )
        }
      }
      guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
        throw Problem(
          "The provider rejected the subscription request. Check the URL or use an export.")
      }
      return (session, bytes, http)
    } catch {
      session.invalidateAndCancel()
      throw error
    }
  }

  static func usage(_ url: URL) async throws -> PlanUsage {
    let (session, _, http) = try await open(url)
    defer { session.invalidateAndCancel() }
    guard let usage = Subscription.metadata(http) else {
      throw Problem("This provider did not report usage or expiry.")
    }
    return usage
  }

  static func request(_ url: URL, defaults: UserDefaults = .standard) -> URLRequest {
    let host = (url.host ?? "").lowercased()
    let key =
      "subscriptionID."
      + SHA256.hash(data: Data(host.utf8)).compactMap { String(format: "%02x", $0) }.joined()
    let identifier = defaults.string(forKey: key) ?? UUID().uuidString
    if defaults.string(forKey: key) == nil { defaults.set(identifier, forKey: key) }
    var request = URLRequest(
      url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 22)
    request.setValue("Happ/4.8.11 (macOS; Cove/0.9.1)", forHTTPHeaderField: "User-Agent")
    request.setValue(identifier, forHTTPHeaderField: "x-hwid")
    request.setValue("macOS", forHTTPHeaderField: "x-device-os")
    return request
  }
  static func redirect(_ request: URLRequest, from origin: URL?) -> URLRequest? {
    guard let url = request.url, url.scheme == "https" else { return nil }
    var next = request
    if url.host?.lowercased() != origin?.host?.lowercased()
      || (url.port ?? 443) != (origin?.port ?? 443)
    {
      next.setValue(nil, forHTTPHeaderField: "x-hwid")
    }
    return next
  }
}
final class HTTPSOnly: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(Subscription.redirect(request, from: response.url))
  }
}
func importGroup(_ input: String, name: String, subscription: Bool) async throws -> Group {
  guard input.utf8.count <= 8_388_608 else {
    throw Problem("Enter a server link or a subscription of up to 8 MB.")
  }
  let source = Importer.unwrap(input)
  var usage: PlanUsage?
  var content = source
  var title = name.trimmingCharacters(in: .whitespacesAndNewlines)
  if subscription {
    guard let url = URL(string: source), url.scheme?.lowercased() == "https", let host = url.host,
      !host.isEmpty, !source.contains(where: { $0.isWhitespace }),
      (1...65535).contains(url.port ?? 443)
    else {
      throw Problem("Use an HTTPS subscription URL. For a server link, choose Paste configuration.")
    }
    let (session, bytes, http) = try await Subscription.open(url)
    defer { session.invalidateAndCancel() }
    usage = Subscription.metadata(http)
    var data = Data()
    for try await byte in bytes {
      guard data.count < 8_388_608 else { throw Problem("The subscription exceeds 8 MB.") }
      data.append(byte)
    }
    guard let body = String(data: data, encoding: .utf8) else {
      throw Problem("The provider returned binary data. Export plain profiles.")
    }
    content = body
    if title.isEmpty {
      let label = http.value(forHTTPHeaderField: "profile-title") ?? host
      title = label.hasPrefix("base64:") ? decode64(String(label.dropFirst(7))) ?? host : label
    }
  }
  let (nodes, skip) = try Importer.parse(content)
  return Group(
    name: title.isEmpty ? (nodes.count == 1 ? nodes[0].name : "Imported servers") : title,
    source: subscription ? source : nil, servers: nodes, skipped: skip, usage: usage)
}
