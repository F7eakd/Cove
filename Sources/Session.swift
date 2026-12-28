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
  let allServersID = UUID()
  // Keep an already running transport alive if its source is removed.
  // Never serialize the removed profile back into the library.
  @Published var sessionOnlyServer: Server?
  @Published var removal: Group?
  var currentServer: Server? { sessionOnlyServer ?? library.server }
  var currentID: String? { sessionOnlyServer?.id ?? library.selected }
  var currentGroup: Group? { sessionOnlyServer == nil ? library.selectedGroup : nil }
  @Published var importedID: UUID?
  @Published private(set) var rankRevision = 0
  private var rankUpdate: Task<Void, Never>?
  private func rankTime(_ id: String) -> Int? {
    if batch != nil && probing.contains(id) { return Int.max - 1 }
    return results[id]?.latency
  }
  private func rebuildSections(_ value: Library) {
    sections = value.sections.map { section in
      guard !results.isEmpty else { return section }
      return ServerSection(
        group: section.group, nodes: section.nodes.fastestFirst(rankTime))
    }
  }
  func syncRanking() {
    rebuildSections(library)
    rankRevision += 1
  }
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
  @Published var importing = false
  var canImport: Bool { editable && !importing && speedID == nil && batch == nil }
  @Published var pendingMode: Mode?
  private var pendingLock: Rules?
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
      rebuildSections(candidate)
      library = candidate
      return true
    } catch {
      warning = error.localizedDescription
      return false
    }
  }
  func choose(_ s: Server, in group: Group? = nil) {
    let changed = currentID != s.id
    guard editable, changed || (group != nil && currentGroup?.id != group?.id) else {
      return
    }
    if library.rules.locked, phase == .on {
      do { _ = try Endpoint(s) } catch {
        warning = error.localizedDescription
        return
      }
    }
    var next = library
    next.select(s, in: group)
    guard save(next) else { return }
    sessionOnlyServer = nil
    if changed, phase == .on { stop(reconnect: true) }
  }
  var canManageGroups: Bool { canImport && !scanning && refreshingPlan == nil }
  private func saveGroups(_ next: Library) -> Bool {
    let active = phase == .on ? currentServer : nil
    guard save(next) else { return false }
    if let active {
      sessionOnlyServer = active.id == next.selected ? nil : active
    }
    return true
  }
  func remove(_ group: Group) {
    guard canManageGroups, library.groups.contains(where: { $0.id == group.id }) else { return }
    var next = library
    next.removeGroup(group.id)
    _ = saveGroups(next)
  }
  @Published var refreshingPlan: UUID?
  func updateUsage(_ group: Group) {
    guard refreshingPlan == nil, !importing, let source = group.source,
      let url = URL(string: source)
    else { return }
    refreshingPlan = group.id
    Task {
      defer { refreshingPlan = nil }
      do {
        let usage = try await Subscription.usage(url)
        var next = library
        guard
          let i = next.groups.firstIndex(where: { $0.id == group.id && $0.updated == group.updated }
          )
        else { return }
        next.groups[i].usage = usage
        save(next)
      } catch {
        warning =
          (error as? Problem)?.message
          ?? "Subscription download failed. Check connectivity and provider access."
      }
    }
  }
  func pasteServers() {
    guard let input = NSPasteboard.general.string(forType: .string) else {
      warning = "Copy a subscription, server link, Base64 or JSON first."
      return
    }
    add(input)
  }
  func add(_ input: String, name: String = "", mode: ImportMode = .automatic, replace: Group? = nil)
  {
    guard canManageGroups else {
      warning = "Wait for the current operation to finish before importing."
      return
    }
    guard tab != 2 || !modified else {
      warning = "Save or discard routing changes before importing."
      return
    }
    let remote = mode.isSubscription(input)
    importing = true
    Task {
      defer { importing = false }
      do {
        var group = try await importGroup(input, name: name, subscription: remote)
        guard editable, tab != 2 || !modified else {
          warning = "Wait for the current operation to finish before importing."
          return
        }
        var next = library
        // Pin the old selection before inserting another feed with identical profiles.
        next.selectedGroupID = library.selectedGroup?.id
        let existing =
          replace
          ?? next.groups.first {
            if let source = group.source { return $0.source == source }
            return $0.source == nil && $0.servers.map(\.id) == group.servers.map(\.id)
          }
        if let old = existing, let i = next.groups.firstIndex(where: { $0.id == old.id }) {
          if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { group.name = old.name }
          group.id = old.id
          next.refresh(group, at: i)
        } else {
          next.groups.insert(group, at: 0)
        }
        if next.server == nil, let first = group.servers.first { next.select(first, in: group) }
        if replace == nil { next.collapsedSections?.remove(group.id.uuidString) }
        if let retained = sessionOnlyServer, group.servers.contains(where: { $0.id == retained.id })
        {
          next.select(retained, in: group)
        }
        if saveGroups(next) {
          if replace == nil {
            importedID = tab == 1 ? group.id : nil
          }
          adding = false
          if replace == nil { tab = 1 }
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
    if currentServer == nil {
      tab = 3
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
  private func checkSystemProxy() throws {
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
  func start() {
    guard canEdit, let server = currentServer else { return }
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
        if rules.mode == .system { try checkSystemProxy() }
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
  func stop(reconnect: Bool = false, automatic: Bool = false, afterStop: (() -> Void)? = nil) {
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
      if !reconnect && afterStop == nil { sessionOnlyServer = nil }
      phase = .off
      if reconnect { start() }
      afterStop?()
    }
  }
  private func unlockFirewall() async throws {
    if TunnelClient.installed {
      let message = try JSONEncoder().encode(TunnelRequest.unlock)
      if await TunnelClient.call(message) == 0 || !Shield.armed { return }
    }
    // A lock can predate the helper, including after an app update.
    try await Task.detached {
      let p = try Engine.authorize(Shield.unlock)
      p.waitUntilExit()
      guard p.terminationStatus == 0 else {
        throw Problem("Unlock failed or was cancelled. Check the firewall before reconnecting.")
      }
    }.value
  }
  private func releaseLock(then candidate: Rules, reconnect: Bool = false) {
    guard canEdit else { return }
    busy = true
    Task {
      do {
        try await unlockFirewall()
        guard !Shield.armed else {
          throw Problem("Unlock failed or was cancelled. Check the firewall before reconnecting.")
        }
        busy = false
        locked = false
        commitRules(candidate, confirmed: true)
        if reconnect, library.rules == candidate { start() } else { sessionOnlyServer = nil }
      } catch {
        busy = false
        locked = Shield.armed
        sessionOnlyServer = nil
        warning = error.localizedDescription
      }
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
  var canChangeRouting: Bool { editable && !modified }
  func selectMode(_ mode: Mode) {
    guard canChangeRouting, mode != library.rules.mode else { return }
    if mode != .tunnel
      && (locked || library.rules.locked
        || (library.rules.mode == .tunnel && !library.rules.apps.isEmpty))
    {
      pendingMode = mode
      return
    }
    switchMode(mode)
  }
  func switchMode(_ mode: Mode) {
    guard canChangeRouting else { return }
    var candidate = library.rules
    candidate.mode = mode
    if mode != .tunnel { candidate.locked = false }
    applySidebar(candidate)
  }
  func setBypass(_ enabled: Bool) {
    guard canChangeRouting, !locked, !library.rules.locked else { return }
    var candidate = library.rules
    candidate.local = enabled
    applySidebar(candidate)
  }
  func setKillSwitch(_ enabled: Bool) {
    guard canChangeRouting else { return }
    if !enabled && locked {
      confirmUnlock = true
      return
    }
    var candidate = library.rules
    candidate.locked = enabled
    if enabled { candidate.mode = .tunnel }
    applySidebar(candidate)
  }
  func confirmDisableLock() {
    var candidate = library.rules
    candidate.locked = false
    applySidebar(candidate)
  }
  private func applySidebar(_ candidate: Rules) {
    if phase == .on, candidate.mode == .system, library.rules.mode != .system {
      do { try checkSystemProxy() } catch {
        warning = error.localizedDescription
        return
      }
    }
    if locked && !candidate.locked {
      do {
        try candidate.effective.validate()
        _ = try candidate.effective.destinationRules("direct")
        if candidate.mode != .tunnel { _ = try Engine.localPort(candidate.port) }
      } catch {
        warning = error.localizedDescription
        return
      }
      if phase == .on {
        stop { self.releaseLock(then: candidate, reconnect: true) }
      } else {
        releaseLock(then: candidate)
      }
    } else {
      commitRules(candidate, confirmed: false)
    }
  }
  func cancelLock() { pendingLock = nil }
  func confirmEnableLock() {
    if let candidate = pendingLock {
      pendingLock = nil
      commitRules(candidate, confirmed: true)
    } else {
      start()
    }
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
      if rules.locked, phase == .on, let server = currentServer {
        _ = try Endpoint(server)
        if !library.rules.locked && !confirmed {
          pendingLock = candidate
          confirmLock = true
          return
        }
      }
      var next = library
      next.rules = candidate
      guard save(next) else { return }
      draft = candidate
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
  var canPingGroup: Bool {
    !importing && !scanning && speedID == nil && batch == nil && probing.isEmpty && checking.isEmpty
      && editable && !locked
  }
  func quickServers(in group: Group) -> [Server] {
    Insight.unique(group.servers).fastestFirst(rankTime)
  }
  func pingAll(_ group: Group? = nil) {
    let target = group?.id ?? allServersID
    if batch == target {
      batchTask?.cancel()
      return
    }
    guard canPingGroup else { return }
    let nodes = Insight.unique(group?.servers ?? library.groups.flatMap(\.servers))
    guard !nodes.isEmpty else { return }
    let token = serial
    batch = target
    progress = 0
    total = nodes.count
    probing = Set(nodes.map(\.id))
    rebuildSections(library)
    let activeID = phase == .on ? currentID : nil
    let activePort = phase == .on ? upstream : nil
    batchTask = Task {
      await BatchPing.run(nodes, activeID: activeID, activePort: activePort) { id, ms in
        guard self.serial == token, !Task.isCancelled else { return }
        self.recordPing(id, ms)
      }
      rankUpdate?.cancel()
      rankUpdate = nil
      probing.removeAll()
      batch = nil
      batchTask = nil
      syncRanking()
    }
  }

  private func recordPing(_ id: String, _ ms: Int?) {
    guard probing.remove(id) != nil else { return }
    updatePing(id, ms: ms)
    progress += 1
    if progress == 1 {
      syncRanking()
      return
    }
    // Merge bursts into a single move, without waiting for the slowest profile.
    guard rankUpdate == nil else { return }
    rankUpdate = Task {
      do { try await Task.sleep(for: .milliseconds(65)) } catch { return }
      syncRanking()
      rankUpdate = nil
    }
  }
  private func updatePing(_ id: String, ms: Int?, ip: String? = nil) {
    var result = results[id] ?? ServerResult()
    if let ip, ip != result.ip { result = ServerResult(ip: ip) }
    result.latency = ms
    result.pingFailed = ms == nil
    if ms == nil { speeds[id] = nil }
    results[id] = result
  }
  func unreachable(_ node: Server) -> Bool { results[node.id]?.pingFailed == true }
  func canProbe(_ node: Server) -> Bool {
    batch == nil && !scanning && speedID == nil && editable && !checking.contains(node.id)
      && !probing.contains(node.id) && probing.count < 3
      && (!locked || (phase == .on && currentID == node.id && upstream != nil))
  }
  func probe(_ node: Server) async {
    let id = node.id
    guard canProbe(node), !Task.isCancelled else { return }
    probing.insert(id)
    defer { probing.remove(id) }
    let port = phase == .on && currentID == id ? upstream : nil
    let token = serial
    let (ip, ms) = await Task.detached(priority: .utility) {
      let ms = Insight.latency(node, active: port)
      return (Insight.resolve(node.host), ms)
    }.value
    guard !Task.isCancelled, token == serial else { return }
    updatePing(id, ms: ms, ip: ip)
    syncRanking()
  }
  func canCheckIP(_ node: Server) -> Bool {
    !unreachable(node) && speedID == nil && editable && batch == nil && !scanning
      && !probing.contains(node.id) && !checking.contains(node.id)
  }
  func checkIP(_ node: Server, web: Bool = false) {
    let id = node.id
    guard canCheckIP(node) else { return }
    checking.insert(id)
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
      if result.ip == nil {
        result.ip = ip
      } else if ip != result.ip {
        result = ServerResult(ip: ip)
      }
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
      syncRanking()
    }
  }
}

extension Session {
  func canTestSpeed(_ node: Server) -> Bool {
    !unreachable(node) && editable && !scanning && speedID == nil && batch == nil && probing.isEmpty
      && checking.isEmpty
      && (!locked || (phase == .on && currentID == node.id && upstream != nil))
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
    let active = phase == .on && currentID == id ? upstream : nil
    let needsPing = results[id]?.latency == nil
    speedJob = job
    speedID = id
    interimDown = nil
    speedPhase = .preparing
    Task {
      let result = await Task.detached(priority: .utility) {
        job.run(node, active: active, verify: needsPing) { stage, down in
          Task { @MainActor in
            guard self.speedJob === job, !job.cancelled else { return }
            self.speedPhase = stage
            self.interimDown = down
          }
        }
      }.value
      guard speedJob === job else { return }
      if !job.cancelled, token == serial {
        if needsPing {
          updatePing(id, ms: result.latency)
          syncRanking()
        }
        if !unreachable(node) { speeds[id] = result }
      }
      speedJob = nil
      speedID = nil
      interimDown = nil
    }
  }
}
