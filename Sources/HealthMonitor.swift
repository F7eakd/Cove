import Foundation
import Network
import UserNotifications

private final class AlertPresenter: NSObject, UNUserNotificationCenterDelegate {
  static let shared = AlertPresenter()
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list])
  }
}

extension Session {
  func setAutomaticSwitch(_ enabled: Bool) {
    guard enabled != automaticSwitch else { return }
    automaticSwitch = enabled
    UserDefaults.standard.set(enabled, forKey: "automaticSwitch")
    resetMonitor()
    guard enabled else { return }
    checkNotificationAccess(request: true)
    startMonitor()
  }
  func checkNotificationAccess(request: Bool = false) {
    guard automaticSwitch else { return }
    let center = UNUserNotificationCenter.current()
    center.delegate = AlertPresenter.shared
    Task {
      if request { _ = try? await center.requestAuthorization(options: [.alert]) }
      let settings = await center.notificationSettings()
      notificationsBlocked = settings.authorizationStatus == .denied
    }
  }
  private func reportOutage() {
    let content = UNMutableNotificationContent()
    content.title = L("Server not responding")
    content.body = L("Cove is checking your other servers.")
    let request = UNNotificationRequest(
      identifier: "cove.server.outage", content: content, trigger: nil)
    UNUserNotificationCenter.current().add(request) { _ in }
  }
  func resetMonitor(keepIncident: Bool = false) {
    monitorTask?.cancel()
    monitorTask = nil
    scanning = false
    if !keepIncident {
      outage.recover()
      connectionNotice = nil
    }
  }
  private func currentMonitor(_ token: Int, _ port: Int) -> Bool {
    !Task.isCancelled && automaticSwitch && phase == .on && serial == token && upstream == port
  }
  func startMonitor() {
    monitorTask?.cancel()
    guard automaticSwitch, phase == .on, let active = currentServer, let port = upstream else {
      return
    }
    let token = serial
    monitorTask = Task { [weak self] in
      guard let validPort = UInt16(exactly: port), validPort > 0 else { return }
      let probe = HealthProbe(validPort)
      defer { probe.close() }
      var delay = self?.outage.incident == true ? 2 : 60
      var retryDelay = 60
      while self?.currentMonitor(token, port) == true {
        let interval =
          delay >= 60 && ProcessInfo.processInfo.isLowPowerModeEnabled ? delay * 2 : delay
        do {
          try await Task.sleep(
            for: .seconds(interval), tolerance: .seconds(delay >= 60 ? 5 : 1), clock: .suspending)
        } catch { return }
        guard let self, self.currentMonitor(token, port) else { return }
        guard probe.online else {
          delay = 60
          continue
        }
        if speedID != nil || batch != nil || !probing.isEmpty {
          delay = 8
          continue
        }
        let ok = await probe.responds()
        guard currentMonitor(token, port) else { return }
        guard probe.online else {
          delay = 60
          continue
        }
        if ok {
          if outage.incident { finishRecovery() }
          retryDelay = 60
          delay = 60
          continue
        }
        if speedID != nil || batch != nil || !probing.isEmpty {
          delay = 8
          continue
        }
        if outage.recordFailure(active.id) { reportOutage() }
        connectionNotice = L("Server not responding") + " · " + L("Checking backups…")
        guard outage.attempts < 3 else {
          connectionNotice = L("Automatic switching paused. Choose a server manually.")
          delay = 60
          continue
        }
        scanning = true
        let target = await findBackup(active: active, port: port, token: token, probe: probe)
        guard currentMonitor(token, port) else { return }
        scanning = false
        if let target {
          var next = library
          next.select(target)
          guard save(next) else {
            connectionNotice = L("Couldn’t switch servers.")
            return
          }
          sessionOnlyServer = nil
          outage.attempts += 1
          connectionNotice = L("Switching server…")
          stop(reconnect: true, automatic: true)
          return
        }
        if outage.incident {
          connectionNotice = L("No responding backup. Retrying…")
          delay = retryDelay
          retryDelay = min(300, retryDelay * 2)
        } else {
          delay = 60
          retryDelay = 60
        }
      }
    }
  }
  private func finishRecovery() {
    let switched = outage.attempts > 0
    outage.recover()
    connectionNotice = L(switched ? "Switched to a responding server." : "Connection restored.")
  }
  private func findBackup(active: Server, port: Int, token: Int, probe: HealthProbe) async
    -> Server?
  {
    let strict = library.rules.locked || locked || Shield.armed
    let candidates = outage.candidates(
      library.groups.flatMap(\.servers), active: active.id,
      locked: strict, times: results.compactMapValues(\.latency))
    guard !candidates.isEmpty else { return nil }
    if strict {
      // The lock permits a single numeric endpoint. Never add a firewall
      // exception to race alternatives, or start a split route under a lock.
      guard library.rules.locked && Shield.armed else { return nil }
      return candidates.first
    }
    let ranked = await FailoverPolicy.rank(candidates) { node in
      Insight.latency(node, active: nil, allowFallback: true)
    }
    guard currentMonitor(token, port), !Shield.armed else { return nil }
    var measured = results
    for (node, ms) in ranked {
      measured[node.id, default: ServerResult()].latency = ms
      measured[node.id]?.pingFailed = false
    }
    results = measured
    syncRanking()
    guard let winner = ranked.first else { return nil }
    // Avoid disrupting a connection that recovered during the scan.
    if await probe.responds() {
      if currentMonitor(token, port) { finishRecovery() }
      return nil
    }
    return probe.online ? winner.0 : nil
  }
}
