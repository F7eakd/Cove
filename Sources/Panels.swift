import ServiceManagement
import SwiftUI

let buildLabel =
  "Cove " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") + " ("
  + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") + ")"

struct Modes: View {
  @EnvironmentObject var model: Session
  var body: some View {
    ForEach(Mode.allCases, id: \.self) { mode in
      Button {
        model.selectMode(mode)
      } label: {
        if mode == model.library.rules.mode {
          Label(L(mode.rawValue), systemImage: "checkmark")
        } else {
          Text(L(mode.rawValue))
        }
      }.disabled(mode != .tunnel && (model.requiresTunnel))
    }
    if model.requiresTunnel {
      Divider()
      Text(L("App rules and the kill switch require TUN."))
    }
  }
}
struct LoginToggle: View {
  @EnvironmentObject var model: Session
  var body: some View {
    Toggle(L("Open at login"), isOn: Binding(get: { model.login }, set: model.setLogin))
      .toggleStyle(.switch)
      .onAppear { model.syncLogin() }
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
      ) { _ in model.syncLogin() }
  }
}
struct Preferences: View {
  @AppStorage("language") var language = "en"
  @EnvironmentObject var model: Session
  @LocalState var apiKey = ""
  @LocalState var invalid = false
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(L("Settings")).font(.title2.bold())
      VStack(spacing: 12) {
        Picker(L("Language"), selection: $language) {
          Text(verbatim: "English").tag("en")
          Text(verbatim: "Русский").tag("ru")
          Text(verbatim: "简体中文").tag("zh-Hans")
        }
        Divider()
        LoginToggle()
        Divider()
        Toggle(
          L("Automatic server switching"),
          isOn: Binding(get: { model.automaticSwitch }, set: model.setAutomaticSwitch)
        ).toggleStyle(.switch)
          .onAppear { model.checkNotificationAccess() }
        if model.automaticSwitch {
          Text(
            L(
              model.notificationsBlocked
                ? "Enable Cove notifications in System Settings to receive alerts."
                : "After two failed checks, Cove alerts you and selects the fastest responding backup. With the kill switch, it uses previous pings."
            )
          )
          .font(.caption).foregroundStyle(
            model.notificationsBlocked ? Color.orange : Color.secondary
          )
          .fixedSize(horizontal: false, vertical: true)
        }
        Divider()
        HStack {
          Label(L("Tunnel helper"), systemImage: "network")
          Spacer()
          if model.busy {
            ProgressView().controlSize(.small)
          } else if model.helperReady {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
          }
          if model.helperPresent {
            Button(L("Remove")) { model.configureHelper(remove: true) }
          }
          if !model.helperReady {
            Button(L(model.helperPresent ? "Update" : "Install")) {
              model.configureHelper(remove: false)
            }
          }
        }.disabled(!model.canEdit || model.locked)
        Text(
          L(
            model.helperError
              ? TunnelClient.failed.message
              : "TUN requests approval once per build. The helper starts on demand.")
        ).font(.caption).foregroundStyle(model.helperError ? Color.red : Color.secondary).fixedSize(
          horizontal: false, vertical: true)
        Divider()
        SecureField(L("Ping0 API key (optional)"), text: $apiKey)
        if invalid { Text(L("Check the Ping0 API key.")).foregroundStyle(.red) }
      }.padding(14).background(.background, in: RoundedRectangle(cornerRadius: 13))
      Text(
        L(
          "Check IP uses Proxycheck for free. Enter a paid Ping0 key to use its score instead. The Ping0 link opens the server IP report in your browser."
        )
      ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Text(buildLabel).foregroundStyle(.secondary)
        Spacer()
        Button(L("Done")) {
          let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
          guard key.isEmpty || Insight.validKey(key) else {
            invalid = true
            return
          }
          var next = model.library
          next.ping0Key = key.isEmpty ? nil : key
          if next.ping0Key == model.library.ping0Key || model.save(next) {
            model.settings = false
          } else {
            invalid = true
          }
        }.keyboardShortcut(.defaultAction)
      }
    }.padding(22).frame(width: 360).onAppear { apiKey = model.library.ping0Key ?? "" }
  }
}
struct Stats: View {
  @EnvironmentObject var model: Session
  @Environment(\.controlActiveState) var state
  func column(_ icon: String, _ label: String, _ number: Int64?) -> some View {
    VStack(spacing: 3) {
      Label(L(label), systemImage: icon).font(.caption).foregroundStyle(.secondary)
      Text(number.map(Traffic.format) ?? "—").font(
        .system(.body, design: .rounded).weight(.semibold)
      ).monospacedDigit()
    }.frame(maxWidth: .infinity)
  }
  var body: some View {
    VStack(spacing: 9) {
      HStack(spacing: 6) {
        Text(L("Exit IP")).foregroundStyle(.secondary)
        if let ip = model.exitAddress {
          Text(Country.flag(ip))
          Text(ip).textSelection(.enabled).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        } else {
          Text("—")
        }
      }.font(.callout)
      HStack(spacing: 0) {
        column("arrow.down", "Downloaded", model.traffic?.down)
        Divider().frame(height: 25)
        column("arrow.up", "Uploaded", model.traffic?.up)
      }
    }.task(id: "\(model.serial)-\(model.phase.rawValue)-\(state == .inactive)") {
      guard state != .inactive, model.phase == .on else { return }
      while !Task.isCancelled {
        await model.sample()
        try? await Task.sleep(for: .seconds(3))
      }
    }
  }
}
struct Controls: View {
  @EnvironmentObject var model: Session
  @Environment(\.openWindow) var open
  @AppStorage("language") var language = "en"
  @LocalState var search = ""
  func show() {
    open(id: "compact")
    NSApp.activate()
  }
  var body: some View {
    VStack(spacing: 11) {
      HStack {
        Image(systemName: model.locked ? "lock.shield.fill" : "shield.fill").foregroundStyle(
          model.phase == .on ? Color.mint : .secondary)
        Text(L(model.phase.rawValue)).font(.headline)
        Spacer()
        if model.phase == .on { Text(model.started, style: .timer).fixedSize().monospacedDigit() }
      }
      if model.phase == .on { Stats() }
      Button {
        if model.draft.locked && model.phase == .off || model.library.server == nil { show() }
        model.toggle()
      } label: {
        Text(
          L(
            model.phase == .on
              ? "Disconnect" : model.library.server == nil ? "Add server" : "Connect")
        ).frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent).controlSize(.large).disabled(!model.editable)
      Divider()
      Menu(L(model.library.rules.mode.rawValue)) { Modes() }.disabled(!model.editable)
      TextField(L("Search servers"), text: $search)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 4) {
          ForEach(model.sections) { section in
            let nodes = section.nodes.filter {
              search.isEmpty
                || ($0.title + " " + $0.host + " " + $0.kind).localizedCaseInsensitiveContains(
                  search)
            }
            if !nodes.isEmpty {
              SectionTitle(section: section, searching: !search.isEmpty, count: nodes.count).font(
                .caption)
              if !search.isEmpty || model.library.collapsedSections?.contains(section.id) != true {
                ForEach(nodes) { node in
                  HStack(spacing: 3) {
                    Button {
                      model.choose(node)
                    } label: {
                      HStack {
                        Text(Country.flag(model.results[node.id]?.ip ?? node.host))
                        Text(node.title).lineLimit(1)
                        Spacer()
                        if model.library.selected == node.id {
                          Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                      }.padding(.horizontal, 7).frame(height: 28).contentShape(Rectangle())
                        .background(
                          model.library.selected == node.id
                            ? Color.accentColor.opacity(0.13) : .clear,
                          in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain)
                    StarButton(node: node)
                  }
                }
              }
            }
          }
        }
      }.frame(height: 144).disabled(!model.editable)
      Divider()
      LoginToggle().controlSize(.small)
      HStack {
        Button(L("Open Cove")) { show() }
        Spacer()
        Button(L("Quit Cove")) { NSApp.terminate(nil) }.keyboardShortcut("q")
      }
    }.padding(15).frame(width: 310).environment(\.locale, Locale(identifier: language))
      .onChange(of: model.warning) { if model.warning != nil { show() } }
  }
}
struct ServerCard: View {
  @EnvironmentObject var model: Session
  let node: Server
  var body: some View {
    let result = model.results[node.id] ?? ServerResult()
    let ip = result.ip ?? node.host
    let flag = Country.flag(ip)
    let selected = model.library.selected == node.id
    let pending = model.probing.contains(node.id) || model.checking.contains(node.id)
    let badge = ServerColor.protocolTint(node.kind)
    let ping = model.probing.contains(node.id) ? Color.teal : ServerColor.latency(result)
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 6) {
        Button {
          model.choose(node)
        } label: {
          HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
              Text(node.title).font(.headline).lineLimit(1)
              HStack(spacing: 5) {
                if flag.isEmpty { Image(systemName: "globe") } else { Text(flag) }
                Text(ip).monospacedDigit().lineLimit(1).truncationMode(.middle)
              }.font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 2)
            Text(node.kind.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(badge)
              .padding(.horizontal, 8).padding(.vertical, 4).background(
                badge.opacity(0.13), in: Capsule())
            Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(.title3)
              .foregroundStyle(selected ? Color.accentColor : .secondary.opacity(0.5))
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!model.editable)
        StarButton(node: node)
      }
      HStack(spacing: 10) {
        Button {
          Task { await model.probe(node) }
        } label: {
          Label(
            model.probing.contains(node.id)
              ? "…"
              : result.latency.map { ($0 == 0 ? "<1" : String($0)) + " " + L("ms") }
                ?? L(result.pingFailed ? "No reply" : "Ping"), systemImage: "waveform.path.ecg")
        }.tint(ping).foregroundStyle(ping).fontWeight(.semibold).monospacedDigit().help(
          L("Time an HTTPS request through this profile.")
        )
        .disabled(model.probing.count >= 3 || (model.locked && (model.phase != .on || !selected)))
        Button {
          model.checkIP(node)
        } label: {
          Label(
            model.checking.contains(node.id)
              ? "…"
              : result.risk.map { (result.viaPing0 ? "Ping0" : "Proxycheck") + " · \($0)/100" }
                ?? L(result.riskFailed ? "Retry check" : "Check IP"),
            systemImage: "shield.lefthalf.filled")
        }.help(
          model.library.ping0Key == nil
            ? L("Free IP risk score via Proxycheck") : L("Check this server IP with Ping0."))
        Spacer(minLength: 0)
        Button {
          model.checkIP(node, web: true)
        } label: {
          Label("Ping0", systemImage: "arrow.up.right.square")
        }.buttonStyle(.borderless).help(L("Open the Ping0 report in your browser"))
      }.buttonStyle(.bordered).controlSize(.small).disabled(
        pending || !model.editable || model.batch != nil || model.speedID != nil || model.scanning)
      SpeedRow(node: node)
      if let risk = result.risk {
        let low = risk <= (result.viaPing0 ? 50 : 33)
        let high = risk >= (result.viaPing0 ? 70 : 67)
        let color: Color = low ? .green : high ? .red : .orange
        HStack {
          ProgressView(value: Double(risk), total: 100).tint(color)
          Text(L(low ? "Low risk" : high ? "High risk" : "Elevated")).font(.caption.weight(.medium))
            .foregroundStyle(color)
        }
      } else if result.riskFailed {
        Text(L("Score unavailable. Check the IP or try again later.")).font(.caption)
          .foregroundStyle(.secondary)
      }
    }.padding(12).background(.background.opacity(0.85), in: RoundedRectangle(cornerRadius: 14))
      .overlay(
        RoundedRectangle(cornerRadius: 14).stroke(
          selected ? Color.accentColor.opacity(0.6) : .secondary.opacity(0.13),
          lineWidth: selected ? 1.5 : 1))
  }
}

struct SpeedRow: View {
  @EnvironmentObject var model: Session
  let node: Server
  private func rate(_ value: Double?, _ download: Bool) -> some View {
    let label =
      value.map {
        $0 < 0.1 ? "<0.1" : $0.formatted(.number.precision(.fractionLength($0 >= 100 ? 0 : 1)))
      } ?? "—"
    return Label(label, systemImage: download ? "arrow.down" : "arrow.up")
      .monospacedDigit().fontWeight(.semibold).foregroundStyle(download ? Color.blue : Color.purple)
      .accessibilityLabel(L(download ? "Download" : "Upload") + " " + label + " " + L("Mbps"))
  }
  var body: some View {
    let id = node.id
    let blocked = model.locked && (model.phase != .on || model.library.selected != id)
    HStack(spacing: 8) {
      if model.speedID == id {
        ProgressView().controlSize(.small).tint(.indigo)
        Text(L(model.speedPhase.rawValue)).foregroundStyle(.indigo)
        Spacer()
        if let down = model.interimDown {
          rate(down, true)
          Text(L("Mbps")).foregroundStyle(.secondary)
        }
        Button(L("Stop")) { model.cancelSpeed() }.disabled(model.speedPhase == .stopping)
      } else {
        Button {
          model.testSpeed(node)
        } label: {
          Label(L("Speed test"), systemImage: "speedometer")
        }.tint(.indigo).foregroundStyle(.indigo).fontWeight(.semibold).disabled(
          !model.canTestSpeed(node)
        )
        .help(
          L(
            blocked
              ? "Firewall lock restricts tests to the active server."
              : "Test via Cloudflare (10 MB down, 3 MB up)."))
        Spacer(minLength: 0)
        if let result = model.speeds[id] {
          if result.down == nil && result.up == nil {
            Text(L("Test failed")).foregroundStyle(.red)
          } else {
            rate(result.down, true)
            rate(result.up, false)
            Text(L("Mbps")).foregroundStyle(.secondary)
          }
        }
      }
    }.buttonStyle(.bordered).controlSize(.small).font(.callout).lineLimit(1).minimumScaleFactor(0.8)
  }
}
