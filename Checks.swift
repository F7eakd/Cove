import Foundation

@main struct Checks {
  static func main() async throws {
    precondition(Country.code("8.8.8.8") == "US")
    precondition(Country.flag("8.8.8.8") == "🇺🇸")
    precondition(Country.code("2001:4860:4860::8888") != nil)
    precondition(Country.flag("127.0.0.1").isEmpty)
    precondition(Country.code("example.org") == nil)
    precondition(L("Home") == "Home")
    var applied = Rules()
    precondition(applied.routingSummary == "Local proxy · Bypass LAN")
    applied.mode = .system
    applied.local = false
    precondition(applied.routingSummary == "System proxy · All traffic")
    applied.mode = .tunnel
    applied.domains = "example.org"
    precondition(applied.routingSummary == "TUN · Bypass")
    applied.policy = .only
    precondition(applied.routingSummary == "TUN · Proxy only")
    applied.locked = true
    precondition(applied.routingSummary == "TUN · Kill switch")
    print("Home routing summaries OK")
    for (response, expected) in [
      ("204 0.000232", 0), ("204 0.017921", 18), ("204 0.500222", 500), ("200 0.001", nil),
      ("204 nan", nil), ("000 0", nil), ("204 0.0", nil), ("204 1.3249", 1325),
    ] {
      precondition(Insight.milliseconds(Data(response.utf8)) == expected)
    }
    let down = SpeedTest.Direction.download
    let up = SpeedTest.Direction.upload
    precondition(down.rate(Data("200 10000000 0.1 1.1".utf8)) == 80)
    precondition(up.rate(Data("200 3000000 1 3".utf8)) == 12)
    for invalid in [
      "200 9999999 0.1 1.1", "302 10000000 0.1 1.1", "200 10000000 nan 2", "200 10000000 1 1",
      "200 10000000 -1 1", "200 10000000 1 inf",
    ] {
      precondition(down.rate(Data(invalid.utf8)) == nil)
    }
    for direction in SpeedTest.Direction.allCases {
      let args = direction.arguments(21001)
      precondition(
        args.contains("--socks5-hostname") && args.contains("127.0.0.1:21001")
          && args.last == direction.url)
      precondition(args.contains("@-") == (direction == .upload))
    }
    let a = try Importer.link("trojan://demo@example.org:443#First")
    #if COVE_CHECKS
      let simulated = SpeedTest().run(a, active: 21001) { _, _ in }
      precondition(simulated.down == 80 && simulated.up == 12)
      let cancel = SpeedTest()
      DispatchQueue.global().asyncAfter(deadline: .now() + 0.15) { cancel.cancel() }
      let begin = Date()
      let stopped = cancel.measure(.download, port: 21002)
      precondition(stopped == nil && cancel.cancelled && Date().timeIntervalSince(begin) < 3)
      precondition(cancel.measure(.upload, port: 21001) == nil)
      print("Speed test proxy, transfer counts, Mbps, partial errors and cancellation OK")
    #endif
    let b = try Importer.link("trojan://demo@example.org:8443#Second")
    precondition(a.host == b.host && a.id != b.id && Insight.unique([a, b, a]).count == 2)
    precondition(Insight.report("8.8.8.8")?.absoluteString == "https://ping0.cc/ip/8.8.8.8")
    precondition(Insight.report("127.0.0.1") == nil && Insight.report("8.8.8.8/path") == nil)
    precondition(
      !Insight.validKey("1234567890123456\nurl")
        && Insight.validKey(String(repeating: "x", count: 32)))
    for (value, expected) in [
      (0 as Any, 0 as Int?), ("58", 58), (100, 100), (-1, nil), (true, nil), (101, nil),
    ] {
      let response = try encodeJSON(["status": "ok", "8.8.8.8": ["risk": value]] as JSON)
      precondition(Insight.freeScore(response, ip: "8.8.8.8") == expected)
      precondition(Insight.freeScore(response, ip: "1.1.1.1") == nil)
    }
    precondition(
      Insight.freeScore(Data(#"{"status":"denied","8.8.8.8":{"risk":0}}"#.utf8), ip: "8.8.8.8")
        == nil)
    print("Free scores, zero risk, invalid results and quota rejection OK")
    let mock = try encodeJSON(["ip": "111.112.113.114", "iprisk": 5] as JSON)
    precondition(Insight.score(mock, ip: "111.112.113.114") == 5)
    precondition(Insight.score(mock, ip: "8.8.8.8") == nil)
    for value: Any in [false, 142, -1, "none", 0.75] {
      let bad = try encodeJSON(["ip": "8.8.8.8", "iprisk": value] as JSON)
      precondition(Insight.score(bad, ip: "8.8.8.8") == nil)
    }
    let legacy = try JSONDecoder().decode(
      Library.self,
      from: encodeJSON(
        [
          "groups": [],
          "rules": try JSONSerialization.jsonObject(with: JSONEncoder().encode(Rules())),
        ] as JSON))
    precondition(
      legacy.ping0Key == nil && legacy.favoriteIDs == nil && legacy.collapsedSections == nil)
    var favorites = legacy
    let probeConfig = HealthProbe.configuration(21001)
    precondition(
      probeConfig.proxyConfigurations.count == 1
        && !probeConfig.proxyConfigurations[0].allowFailover)
    precondition(probeConfig.urlCache == nil && probeConfig.timeoutIntervalForResource == 8)
    var policy = FailoverPolicy()
    precondition(policy.recordFailure(a.id))
    precondition(!policy.recordFailure(a.id))
    let fixed = try Importer.link("trojan://demo@192.0.2.1:443?sni=example.org")
    let faster = try Importer.link("trojan://demo@192.0.2.2:443?sni=example.org")
    let pool = [a, b, b, fixed, faster]
    let times = [fixed.id: 120, faster.id: 90, b.id: 5]
    let strictPool = policy.candidates(pool, active: a.id, locked: true, times: times)
    precondition(strictPool == [faster, fixed])
    let available = policy.candidates(pool, active: a.id, locked: false, times: times)
    precondition(available == [b, faster, fixed])
    let measured = await FailoverPolicy.rank(available) { node in
      if node == b { return nil }
      return node == fixed ? 15 : 43
    }
    precondition(measured.first?.0 == fixed && measured.first?.1 == 15 && measured.count == 2)
    let unavailable = await FailoverPolicy.rank(available) { _ in nil }
    precondition(unavailable.isEmpty)
    precondition(!policy.recordFailure(fixed.id))
    precondition(
      policy.candidates(pool, active: fixed.id, locked: false, times: times) == [b, faster])
    policy.recover()
    precondition(policy.recordFailure(a.id))
    print(
      "Failover: lowest live latency, no backup, alert deduplication, recovery, proxy-only and lock filtering OK"
    )
    let first = Group(name: "One", source: nil, servers: [a, b])
    let second = Group(name: "Two", source: nil, servers: [b])
    favorites.groups = [first, second]
    favorites.selected = a.id
    favorites.toggleFavorite(b.id)
    favorites.toggleSection(first.id.uuidString)
    precondition(favorites.sections.map(\.nodes) == [[b], [a], []])
    precondition(favorites.sections.first?.id == "favorites")
    let encoded = try JSONEncoder().encode(favorites)
    favorites = try JSONDecoder().decode(Library.self, from: encoded)
    precondition(
      favorites.favoriteIDs == [b.id] && favorites.collapsedSections == [first.id.uuidString]
        && favorites.selected == a.id)
    favorites.toggleSection("favorites")
    favorites.toggleFavorite(a.id)
    precondition(
      favorites.collapsedSections == [first.id.uuidString]
        && favorites.sections.first?.nodes == [a, b])
    favorites.toggleFavorite(b.id)
    let rotated = try Importer.link("trojan://updated@example.org:443#First")
    favorites.refresh(Group(name: "New", source: nil, servers: [rotated, b]), at: 0)
    precondition(favorites.favoriteIDs == [rotated.id] && favorites.groups.first?.id == first.id)
    precondition(favorites.collapsedSections == [first.id.uuidString])
    let ambiguous = try Importer.link("trojan://other@example.org:9443#First")
    favorites.refresh(Group(name: "New", source: nil, servers: [a, ambiguous]), at: 0)
    precondition(favorites.favoriteIDs?.isEmpty == true && favorites.sections.count == 2)
    favorites.groups.removeFirst()
    favorites.prunePreferences()
    precondition(favorites.collapsedSections?.isEmpty == true)
    print("Favorites ordering, duplicate profiles, persistence, refresh, collapse and removal OK")
    print(
      "HTTPS timing, distinct profile IDs, Ping0 report and score parsing, old library compatibility OK"
    )
    let titleTest = try Server("🇩🇪  Berlin ⚡️  #12", "example.org", "test", "test", [:])
    precondition(titleTest.title == "Berlin #12")
    print("IPv4/IPv6 flags, private IP, risk response and server names OK")
    let catalog = InstalledApp.scan(extra: ["/Applications/Example (Helper).app"])
    precondition(catalog.contains { $0.path == "/Applications/Example (Helper).app" })
    precondition(Set(catalog.map(\.path)).count == catalog.count)
    var prefs = Rules()
    for app in catalog { prefs.setApp(app.path, enabled: true) }
    precondition(prefs.mode == .tunnel && prefs.apps.count == catalog.count)
    let stored = try JSONEncoder().encode(prefs)
    let restored = try JSONDecoder().decode(Rules.self, from: stored)
    precondition(restored == prefs)
    for policy in Policy.allCases {
      prefs.policy = policy
      try Engine.check("router", prefs.router(upstream: 21001))
    }
    for app in catalog { prefs.setApp(app.path, enabled: false) }
    precondition(prefs.apps.isEmpty)
    print(
      "App discovery, switches, persistence and both routing policies passed for",
      catalog.count - 1, "installed apps and one saved path")
    let id = "e08e73af-0125-4efa-b3bc-bef4f46f80e2"
    let vm = try encodeJSON(
      ["add": "example.org", "port": 443, "id": id, "net": "ws", "tls": "tls", "ps": "VM"] as JSON
    ).base64EncodedString()
    let key = Data(repeating: 1, count: 32).base64EncodedString()
    let lines = [
      "vless://\(id)@example.org:443?security=tls&type=ws&path=%2Fedge#London",
      "vless://\(id)@example.org:443?security=reality&pbk=\(key.dropLast())&sid=12345678&flow=xtls-rprx-vision&sni=example.com",
      "vless://\(id)@example.org:443?type=xhttp&security=tls",
      "trojan://demo@example.org:443?type=grpc&serviceName=test",
      "vmess://" + vm,
      "ss://YWVzLTI1Ni1nY206ZXhhbXBsZQ==@example.org:8080",
      "socks5://example.org:1080", "http://example.org:8888", "https://example.org:443",
      "hy2://password@example.org:443", "tuic://\(id):demo@example.org:443",
      "anytls://pass@example.org:443",
      "wireguard://\(key)@192.0.2.1:51820?publickey=\(key)&address=10.4.0.2%2F32",
    ]
    let suite = "CoveChecks." + UUID().uuidString
    let prefsTest = UserDefaults(suiteName: suite)!
    defer { prefsTest.removePersistentDomain(forName: suite) }
    let origin = URL(string: Importer.unwrap("happ://add/https%3A%2F%2Fexample.org%2Fsub"))!
    let request = Subscription.request(origin, defaults: prefsTest)
    let device = request.value(forHTTPHeaderField: "x-hwid")!
    precondition(request.value(forHTTPHeaderField: "User-Agent")!.hasPrefix("Happ/"))
    precondition(
      Subscription.request(origin, defaults: prefsTest).value(forHTTPHeaderField: "x-hwid")
        == device)
    let foreign = URL(string: "https://other.example.org/sub")!
    precondition(
      Subscription.request(foreign, defaults: prefsTest).value(forHTTPHeaderField: "x-hwid")
        != device)
    precondition(
      Subscription.redirect(request, from: foreign)?.value(forHTTPHeaderField: "x-hwid") == nil)
    precondition(
      Subscription.redirect(URLRequest(url: URL(string: "http://example.org")!), from: origin)
        == nil)
    let notice = "vless://\(id)@127.0.0.1:443#App%20is%20not%20supported"
    for payload in [
      notice, Data(notice.utf8).base64EncodedString(), "App is not supported",
      "Приложение не поддерживается",
    ] {
      do {
        _ = try Importer.parse(payload)
        fatalError("accepted error notice")
      } catch let error as Problem { precondition(error.message == Importer.rejected.message) }
    }
    let mixed = try Importer.parse(notice + "\n" + lines[0])
    precondition(mixed.0.count == 1 && mixed.0.first?.name == "London" && mixed.1 == 1)
    print("Subscription headers, provider isolation, redirects, notices and mixed responses passed")
    let all = lines.joined(separator: "\n")
    let (nodes, skip) = try Importer.parse(Data(all.utf8).base64EncodedString())
    guard skip == 0, nodes.count == lines.count else { throw Problem("Profile count failed") }
    var errors = 0
    for (index, node) in nodes.enumerated() {
      do {
        try Engine.check(Engine.backendName(node), node.backend(port: 21001))
        print(index, node.kind, "OK")
      } catch {
        print(index, node.kind, error.localizedDescription)
        errors += 1
      }
    }
    for mode in Mode.allCases {
      for policy in Policy.allCases {
        var rules = Rules()
        rules.mode = mode
        rules.policy = policy
        rules.domains = "example.org *.foo.org =cdn.example.net 192.0.2.0/24 ::1"
        if mode == .tunnel { rules.apps = ["/Applications/Example (Helper).app"] }
        let router = try rules.router(upstream: 21001, meter: Meter(port: 21002))
        let json = try JSONSerialization.jsonObject(with: router) as! JSON
        precondition((json["experimental"] == nil) == (mode == .tunnel))
        do {
          try Engine.check("router", router)
          print(mode, policy, "OK")
        } catch {
          print(mode, error.localizedDescription)
          try router.write(to: URL(fileURLWithPath: "build/router-test.json"))
          errors += 1
        }
      }
    }
    let group = try Importer.parse(
      "[{\"outbounds\":[{\"protocol\":\"socks\",\"settings\":{\"servers\":[{\"address\":\"example.org\",\"port\":1234}]}},{\"protocol\":\"freedom\"}]}]"
    )
    precondition(group.0.count == 1)
    precondition((try? Importer.parse("happ://crypt5/secret")) == nil)
    precondition((try? Importer.parse("garbage")) == nil)
    guard let pin = TunnelClient.identity else { throw Problem("Missing code hash.") }
    print("Signing identity available:", TunnelClient.identity != nil)
    try TunnelClient.plist(pin).write(to: URL(fileURLWithPath: "build/helper-test.plist"))
    for (name, script) in [
      ("install", try TunnelClient.installScript(pin)), ("remove", TunnelClient.removeScript),
      ("seal", Shield.seal), ("unlock", Shield.unlock),
    ] {
      try script.write(toFile: "build/helper-" + name + ".sh", atomically: true, encoding: .utf8)
    }
    precondition((try? TunnelRequest.decode(Data(count: 512 * 1024 + 1))) == nil)
    precondition((try? TunnelRequest.connect(Rules(), 21001, 100, nil).configuration()) == nil)
    var normal = Rules()
    normal.mode = .tunnel
    normal.domains = "example.org"
    let plainRequest = try TunnelRequest.connect(normal, 21001, 100, nil).configuration()
    try Engine.check("router", plainRequest)
    precondition((try? TunnelRequest.connect(normal, 1, 100, nil).configuration()) == nil)
    precondition((try? TunnelRequest.connect(normal, 21001, 1, nil).configuration()) == nil)
    var strict = Rules()
    strict.mode = .tunnel
    strict.local = false
    strict.locked = true
    for (index, uri) in [
      "trojan://demo@192.0.2.1:443?sni=example.org", "hy2://pass@[2001:db8::1]:8443",
    ].enumerated() {
      let ep = try Endpoint(Importer.link(uri))
      try Shield.install(ep).write(toFile: "build/firewall.sh", atomically: true, encoding: .utf8)
      let config = try strict.router(upstream: 21001, shield: ep)
      try Engine.check("router", config)
      let msg = try JSONEncoder().encode(TunnelRequest.connect(strict, 21001, 100, ep))
      let rebuilt = try TunnelRequest.decode(msg).configuration()
      precondition(rebuilt == config)
      for invalid in ["localhost", "192.0.2.1\n", "1.2.3.4\u{0}bad", "192.0.2.1/32"] {
        let obj = try encodeJSON(["ip": invalid, "port": 443, "udp": false] as JSON)
        let bad = try JSONDecoder().decode(Endpoint.self, from: obj)
        precondition((try? TunnelRequest.connect(strict, 21001, 100, bad).configuration()) == nil)
      }
      precondition((try? TunnelRequest.connect(strict, 21001, 100, nil).configuration()) == nil)
      try ep.pf.write(toFile: "build/firewall-\(index).pf", atomically: true, encoding: .utf8)
      precondition(!String(decoding: config, as: UTF8.self).contains("\"type\":\"local\""))
    }
    precondition((try? Endpoint(nodes[0])) == nil)
    let insecure = try Importer.link("trojan://demo@192.0.2.1:443?allowInsecure=1")
    precondition((try? Endpoint(insecure)) == nil)
    var draft = strict
    draft.policy = .only
    draft.domains = "example.org"
    draft.apps = ["/Applications/Example.app"]
    precondition(draft.effective.terms.isEmpty && draft.effective.apps.isEmpty)
    draft.locked = false
    precondition(draft.effective.terms.count == 1 && draft.effective.apps.count == 1)
    print("Strict IPv4/IPv6 configs passed")
    print("JSON extraction and invalid profiles OK")
    exit(errors == 0 ? 0 : 1)
  }
}
