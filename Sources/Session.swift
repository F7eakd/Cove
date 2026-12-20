import ServiceManagement
import SwiftUI
import SystemConfiguration

func tunnelUp(strict: Bool = false) -> Bool {
  var first: UnsafeMutablePointer<ifaddrs>?
  guard getifaddrs(&first) == 0 else { return false }
  defer { freeifaddrs(first) }
  var cursor = first
  while let p = cursor {
    defer { cursor = p.pointee.ifa_next }
    if strict && String(cString: p.pointee.ifa_name) != "utun87" { continue }
    if let address = p.pointee.ifa_addr, address.pointee.sa_family == AF_INET,
      address.withMemoryRebound(to: sockaddr_in.self, capacity: 1, { $0.pointee.sin_addr.s_addr })
        == inet_addr("172.29.231.1")
    {
      return true
    }
  }
  return false
}
func ready(_ rules: Rules) -> Bool {
  if rules.mode == .tunnel {
    return tunnelUp(strict: rules.locked) && (!rules.locked || Shield.armed)
  }
  if rules.mode == .system {
    let proxy = SCDynamicStoreCopyProxies(nil) as? JSON ?? [:]
    let active = ["HTTP", "HTTPS", "SOCKS"].contains { prefix in
      (proxy[prefix + "Enable"] as? NSNumber)?.boolValue == true
        && (proxy[prefix + "Port"] as? NSNumber)?.intValue == rules.port
        && ["localhost", "127.0.0.1"].contains(proxy[prefix + "Proxy"] as? String ?? "")
    }
    guard active else { return false }
  }
  return accepts(rules.port)
}
@MainActor final class Session: ObservableObject {
  enum Phase: String {
    case off = "Disconnected"
    case starting = "Starting"
    case on = "Running"
    case stopping = "Stopping"
  }
  @Published var library = Library()
  private(set) var sections: [ServerSection] = []
  func star(_ node: Server) {
    var next = library
    next.toggleFavorite(node.id)
    save(next)
  }
  func fold(_ section: ServerSection) {
    var next = library
    next.toggleSection(section.id)
    save(next)
  }
  @Published var phase = Phase.off
  @Published var warning: String?
  @Published var automaticSwitch = UserDefaults.standard.bool(forKey: "automaticSwitch")
  @Published var notificationsBlocked = false
  @Published var connectionNotice: String?
  @Published var scanning = false
  var outage = FailoverPolicy()
  var monitorTask: Task<Void, Never>?
  @Published var locked = Shield.armed
  @Published var busy = false
  @Published var started = Date()
  @Published var tab = 0
  @Published var adding = false
  @Published var confirmLock = false
  @Published var confirmUnlock = false
  @Published var draft = Rules()
  @Published var login = SMAppService.mainApp.status == .enabled
  @Published var settings = false
  @Published var exitAddress: String?
  @Published var traffic: Traffic?
  @Published var results: [String: ServerResult] = [:]
  @Published var speedID: String?
  @Published var speedPhase = SpeedPhase.preparing
  @Published var interimDown: Double?
  @Published var speeds: [String: SpeedResult] = [:]
  private var speedJob: SpeedTest?
  @Published var batch: UUID?
  @Published var progress = 0
  @Published var total = 0
  var batchTask: Task<Void, Never>?
  @Published var probing = Set<String>()
  @Published var checking = Set<String>()
  var meter: Meter?
  var upstream: Int?
  var editable: Bool { !busy && (phase == .on || phase == .off) }
  var modified: Bool { draft != library.rules }
  var backend: Process?, router: Process?
  var tunnelJob: Task<Void, Never>?
  @Published var helperReady = TunnelClient.installed
  @Published var helperPresent = TunnelClient.present
  @Published var helperError = false
  func configureHelper(remove: Bool) {
    guard canEdit, !locked else { return }
    busy = true
    helperError = false
    Task {
      defer {
        busy = false
        refreshHelper()
      }
      do { try await Task.detached { try TunnelClient.configure(remove: remove) }.value } catch {
        helperError = true
      }
    }
  }
  func refreshHelper() {
    helperReady = TunnelClient.installed
    helperPresent = TunnelClient.present
  }
  var serial = 0
  var canEdit: Bool { phase == .off && !busy }
  private var opened = false
  private var draining = false
  init() {
    do {
      library = try Vault.read()
      for i in library.groups.indices where library.groups[i].source != nil {
        library.groups[i].servers.removeAll { Importer.unsupported($0.name) }
      }
      sections = library.sections
      draft = library.rules
      opened = true
      checkNotificationAccess()
    } catch {
      warning = "Cove could not unlock its saved profiles. Check Keychain access and reopen Cove."
    }
  }
  @discardableResult func save(_ candidate: Library) -> Bool {
    guard opened else {
      warning = "Reopen Cove to unlock your profiles."
      return false
    }
    do {
      try Vault.save(candidate)
      sections = candidate.sections
      library = candidate
      return true
    } catch {
      warning = error.localizedDescription
      return false
    }
  }
  func choose(_ s: Server) {
    guard editable, library.selected != s.id else { return }
    if library.rules.locked, phase == .on {
      do { _ = try Endpoint(s) } catch {
        warning = error.localizedDescription
        return
      }
    }
    var next = library
    next.selected = s.id
    if save(next), phase == .on { stop(reconnect: true) }
  }
  func remove(_ group: Group) {
    guard speedID == nil else { return }
    var next = library
    next.groups.removeAll { $0.id == group.id }
    next.prunePreferences()
    if next.server == nil {
      next.selected = next.groups.lazy.compactMap { $0.servers.first?.id }.first
    }
    save(next)
  }
  func add(_ input: String, name: String, remote: Bool, replace: Group? = nil) {
    guard canEdit, speedID == nil else { return }
    busy = true
    Task {
      defer { busy = false }
      do {
        var group = try await importGroup(input, name: name, subscription: remote)
        var next = library
        if let old = replace, let i = next.groups.firstIndex(where: { $0.id == old.id }) {
          group.id = old.id
          next.refresh(group, at: i)
        } else {
          next.groups.append(group)
        }
        if next.server == nil { next.selected = group.servers.first?.id }
        save(next)
        if library.groups.contains(where: { $0.id == group.id }) {
          adding = false
          tab = 1
        }
      } catch {
        warning =
          (error as? Problem)?.message
          ?? (remote
            ? "Subscription download failed. Check connectivity and provider access."
            : "The pasted configuration could not be decoded.")
      }
    }
  }
  func toggle() {
    if phase == .on {
      stop()
      return
    }
    guard canEdit else { return }
    if library.server == nil {
      adding = true
      return
    }
    if modified {
      apply()
      guard !modified else { return }
    }
    if library.rules.locked { confirmLock = true } else { start() }
  }
  func watch(_ p: Process, token: Int) {
    p.terminationHandler = { [weak self] _ in
      Task { @MainActor in
        guard let self, self.serial == token else { return }
        self.stop()
        self.warning =
          "A network engine exited. Check permissions, server settings and the selected mode."
      }
    }
  }
  func start() {
    guard canEdit, let server = library.server else { return }
    let rules = library.rules.effective
    serial += 1
    let token = serial
    cancelSpeed()
    batchTask?.cancel()
    phase = .starting
    Task { [self] in
      do {
        try rules.validate()
        guard !Shield.armed || rules.locked else {
          throw Problem("Release the kill switch before starting a split route.")
        }
        if rules.mode == .system {
          let settings = SCDynamicStoreCopyProxies(nil) as? JSON ?? [:]
          let flags = [
            "HTTPEnable", "HTTPSEnable", "SOCKSEnable", "ProxyAutoConfigEnable",
            "ProxyAutoDiscoveryEnable",
          ]
          guard !flags.contains(where: { (settings[$0] as? NSNumber)?.boolValue == true }) else {
            throw Problem(
              "An existing system proxy is enabled. Turn it off first or choose Local proxy.")
          }
        }
        if rules.mode == .tunnel {
          guard !tunnelUp(), !rules.locked || if_nametoindex("utun87") == 0 else {
            throw Problem("The virtual interface is in use. Disconnect the previous session first.")
          }
        } else {
          _ = try Engine.localPort(rules.port)
        }
        let port = try Engine.localPort(0)
        guard rules.mode == .tunnel || port != rules.port else {
          throw Problem("Port collision. Try connecting again.")
        }
        let shield = rules.locked ? try Endpoint(server) : nil
        let name = Engine.backendName(server)
        let up = try server.backend(port: port)
        let stats = rules.mode == .tunnel ? nil : Meter(port: try Engine.localPort(0))
        if let stats, stats.port == port || stats.port == rules.port {
          throw Problem("Port collision. Try connecting again.")
        }
        let down = try rules.router(upstream: port, shield: shield, meter: stats)
        try await Task.detached {
          try Engine.check(name, up)
          try Engine.check("router", down)
        }.value
        if rules.mode == .tunnel {
          defer { refreshHelper() }
          try await Task.detached { try TunnelClient.ensure() }.value
        }
        guard token == serial else { return }
        let backend = try Engine.worker(name, up, owner: getpid())
        self.backend = backend
        watch(backend, token: token)
        for _ in 0..<60 {
          if accepts(port) { break }
          try await Task.sleep(nanoseconds: 50_000_000)
          if token != serial { return }
        }
        guard accepts(port), backend.isRunning else {
          throw Problem("The local transport could not start.")
        }
        if rules.mode == .tunnel {
          var requestRules = rules
          requestRules.apps = Array(
            Set(
              rules.apps
                + rules.apps.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path })
          ).sorted()
          let message = try JSONEncoder().encode(
            TunnelRequest.connect(requestRules, port, backend.processIdentifier, shield))
          _ = try TunnelRequest.decode(message).configuration()
          tunnelJob = Task { [weak self] in
            _ = await TunnelClient.call(message)
            guard let self, token == self.serial else { return }
            self.stop()
            self.warning = TunnelClient.failed.message
          }
        } else {
          let router = try Engine.worker("router", down, owner: backend.processIdentifier)
          self.router = router
          watch(router, token: token)
        }
        for _ in 0..<(rules.mode == .tunnel ? 600 : 50) {
          try await Task.sleep(nanoseconds: 200_000_000)
          guard token == serial else { return }
          locked = Shield.armed
          if (rules.mode == .tunnel ? tunnelJob != nil : router?.isRunning == true)
            && backend.isRunning
            && ready(rules)
          {
            started = Date()
            meter = stats
            upstream = port
            phase = .on
            startMonitor()
            Task {
              let ip = await Task.detached(priority: .utility) { Insight.exitIP(port) }.value
              if token == serial { exitAddress = ip }
            }
            return
          }
        }
        throw Problem("Startup timed out. Check authorization and the selected interface.")
      } catch {
        if token == serial {
          stop()
          warning = error.localizedDescription
        }
      }
    }
  }
  func stop(reconnect: Bool = false, automatic: Bool = false) {
    resetMonitor(keepIncident: automatic)
    upstream = nil
    meter = nil
    traffic = nil
    exitAddress = nil
    if draining { return }
    draining = true
    serial += 1
    cancelSpeed()
    batchTask?.cancel()
    phase = .stopping
    let children = [backend, router].compactMap { $0 }
    let pending = tunnelJob
    tunnelJob = nil
    if let backend, backend.isRunning { backend.terminate() }
    self.backend = nil
    self.router = nil
    Task {
      await Task.detached {
        for child in children { child.waitUntilExit() }
      }.value
      await pending?.value
      draining = false
      locked = Shield.armed
      phase = .off
      if reconnect { start() }
    }
  }
  func releaseLock() {
    guard canEdit else { return }
    busy = true
    Task {
      defer {
        busy = false
        locked = Shield.armed
      }
      do {
        if TunnelClient.installed {
          let message = try JSONEncoder().encode(TunnelRequest.unlock)
          if await TunnelClient.call(message) == 0 || !Shield.armed { return }
        }
        do {
          // A lock can predate the helper, including after an app update.
          try await Task.detached {
            let p = try Engine.authorize(Shield.unlock)
            p.waitUntilExit()
            guard p.terminationStatus == 0 else {
              throw Problem(
                "Unlock failed or was cancelled. Check the firewall before reconnecting.")
            }
          }.value
        }
      } catch { warning = error.localizedDescription }
    }
  }
}
struct ServerResult {
  var ip: String?
  var latency: Int?
  var pingFailed = false
  var risk: Int?
  var viaPing0 = false
  var riskFailed = false
}
extension Session {
  func setLogin(_ enabled: Bool) {
    do {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
    } catch { warning = error.localizedDescription }
    syncLogin()
    if enabled && SMAppService.mainApp.status == .requiresApproval {
      SMAppService.openSystemSettingsLoginItems()
    }
  }
  func syncLogin() { login = SMAppService.mainApp.status == .enabled }
  func firstLogin() {
    guard !UserDefaults.standard.bool(forKey: "loginConfigured") else {
      syncLogin()
      return
    }
    UserDefaults.standard.set(true, forKey: "loginConfigured")
    if SMAppService.mainApp.status == .notRegistered { setLogin(true) }
  }
  var requiresTunnel: Bool {
    locked || library.rules.locked || !library.rules.apps.isEmpty || draft.locked
      || !draft.apps.isEmpty
  }
  func selectMode(_ mode: Mode) {
    guard editable, mode == .tunnel || !requiresTunnel, mode != library.rules.mode else { return }
    var candidate = library.rules
    candidate.mode = mode
    commitRules(candidate, confirmed: false)
  }
  func apply(confirmed: Bool = false) {
    commitRules(draft, confirmed: confirmed)
  }
  private func commitRules(_ candidate: Rules, confirmed: Bool) {
    guard editable, candidate != library.rules else { return }
    do {
      let rules = candidate.effective
      try rules.validate()
      _ = try rules.destinationRules("direct")
      if locked && !rules.locked {
        throw Problem("Disconnect and release the firewall lock first.")
      }
      if phase == .on, rules.mode != .tunnel,
        library.rules.mode == .tunnel || rules.port != library.rules.port
      {
        _ = try Engine.localPort(rules.port)
      }
      if rules.locked, phase == .on, let server = library.server {
        _ = try Endpoint(server)
        if !library.rules.locked && !confirmed {
          confirmLock = true
          return
        }
      }
      var next = library
      next.rules = candidate
      guard save(next) else { return }
      draft.mode = candidate.mode
      if phase == .on { stop(reconnect: true) }
    } catch { warning = error.localizedDescription }
  }
  func sample() async {
    guard phase == .on else { return }
    let id = serial
    let amount: Traffic?
    if let meter { amount = await meter.read() } else { amount = Traffic.tunnel() }
    if serial == id, let amount, traffic != amount { traffic = amount }
  }
  func pingAll(_ group: Group) {
    if batch == group.id {
      batchTask?.cancel()
      return
    }
    guard !scanning, speedID == nil, batch == nil, probing.isEmpty, checking.isEmpty, editable,
      !locked
    else {
      return
    }
    let nodes = Insight.unique(group.servers)
    guard !nodes.isEmpty else { return }
    batch = group.id
    progress = 0
    total = nodes.count
    batchTask = Task {
      defer {
        batch = nil
        batchTask = nil
      }
      var remaining = nodes.makeIterator()
      await withTaskGroup(of: Void.self) { tasks in
        for _ in 0..<min(3, nodes.count) {
          if let node = remaining.next() { tasks.addTask { await self.probe(node) } }
        }
        while await tasks.next() != nil {
          progress += 1
          if !Task.isCancelled, let node = remaining.next() {
            tasks.addTask { await self.probe(node) }
          }
        }
      }
    }
  }
  func probe(_ node: Server) async {
    let id = node.id
    guard !scanning, speedID == nil, !Task.isCancelled, editable, !checking.contains(id),
      probing.count < 3,
      !locked || (phase == .on && library.selected == id), probing.insert(id).inserted
    else { return }
    defer { probing.remove(id) }
    let port = phase == .on && library.selected == id ? upstream : nil
    let token = serial
    let (ip, ms) = await Task.detached(priority: .utility) {
      let ms = Insight.latency(node, active: port)
      return (Insight.resolve(node.host), ms)
    }.value
    guard !Task.isCancelled, token == serial else { return }
    var result = results[id] ?? ServerResult()
    if let ip, ip != result.ip { result = ServerResult(ip: ip) }
    result.latency = ms
    result.pingFailed = ms == nil
    results[id] = result
  }
  func checkIP(_ node: Server, web: Bool = false) {
    let id = node.id
    guard speedID == nil, editable, batch == nil, !probing.contains(id),
      checking.insert(id).inserted
    else {
      return
    }
    let key = library.ping0Key
    let port = upstream
    let prior = results[id]?.ip
    Task {
      defer { checking.remove(id) }
      let address = await Task.detached(priority: .utility) { prior ?? Insight.resolve(node.host) }
        .value
      var result = results[id] ?? ServerResult()
      guard let ip = address, let report = Insight.report(ip) else {
        result.risk = nil
        result.riskFailed = true
        results[id] = result
        return
      }
      if ip != result.ip { result = ServerResult(ip: ip) }
      if web {
        NSWorkspace.shared.open(report)
      } else {
        result.viaPing0 = key != nil
        if let key {
          result.risk = await Task.detached(priority: .utility) {
            Insight.risk(ip, key: key, via: port)
          }.value
        } else {
          result.risk = await FreeChecks.shared.check(ip, port: port)
        }
        result.riskFailed = result.risk == nil
      }
      results[id] = result
    }
  }
}

extension Session {
  func canTestSpeed(_ node: Server) -> Bool {
    editable && !scanning && speedID == nil && batch == nil && probing.isEmpty && checking.isEmpty
      && (!locked || (phase == .on && library.selected == node.id && upstream != nil))
  }
  func cancelSpeed() {
    guard let speedJob else { return }
    speedPhase = .stopping
    speedJob.cancel()
  }
  func testSpeed(_ node: Server) {
    guard canTestSpeed(node) else { return }
    let job = SpeedTest()
    let token = serial
    let id = node.id
    let active = phase == .on && library.selected == id ? upstream : nil
    speedJob = job
    speedID = id
    interimDown = nil
    speedPhase = .preparing
    Task {
      let result = await Task.detached(priority: .utility) {
        job.run(node, active: active) { stage, down in
          Task { @MainActor in
            guard self.speedJob === job, !job.cancelled else { return }
            self.speedPhase = stage
            self.interimDown = down
          }
        }
      }.value
      guard speedJob === job else { return }
      if !job.cancelled, token == serial { speeds[id] = result }
      speedJob = nil
      speedID = nil
      interimDown = nil
    }
  }
}
