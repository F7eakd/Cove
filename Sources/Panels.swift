import ServiceManagement
import SwiftUI

let buildLabel =
  "Cove " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") + " ("
  + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") + ")"

struct Modes: View {
  var reveal: (() -> Void)? = nil
  @EnvironmentObject var model: Session
  var body: some View {
    ForEach(Mode.allCases, id: \.self) { mode in
      Button {
        model.selectMode(mode)
        if model.pendingMode != nil { reveal?() }
      } label: {
        if mode == model.library.rules.mode {
          Label(L(mode.title), systemImage: "checkmark")
        } else {
          Text(L(mode.title))
        }
      }.disabled(!model.canChangeRouting)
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
        IconPicker()
        Divider()
        LoginToggle()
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
        Image(systemName: model.locked ? "lock.shield.fill" : "water.waves").foregroundStyle(
          model.phase == .on ? Theme.lemon : .secondary)
        Text(L(model.phase.rawValue)).font(.headline)
        Spacer()
        if model.phase == .on { Text(model.started, style: .timer).fixedSize().monospacedDigit() }
      }
      if model.phase == .on { Stats() }
      Button {
        if model.draft.locked && model.phase == .off || model.currentServer == nil { show() }
        model.toggle()
      } label: {
        Text(
          L(
            model.phase == .on
              ? "Disconnect" : model.currentServer == nil ? "Open Subscriptions" : "Connect")
        ).frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent).controlSize(.large).disabled(!model.editable)
      Divider()
      Menu(L(model.library.rules.mode.title)) { Modes(reveal: show) }.disabled(
        !model.canChangeRouting)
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
                      model.choose(node, in: section.group)
                    } label: {
                      HStack {
                        Text(Country.flag(model.results[node.id]?.ip ?? node.host))
                        Text(node.title).lineLimit(1)
                        Spacer()
                        if model.currentID == node.id {
                          Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                      }.padding(.horizontal, 7).frame(height: 28).contentShape(Rectangle())
                        .background(
                          model.currentID == node.id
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
  @LocalState private var expanded = false
  @LocalState private var hovering = false
  @Environment(\.accessibilityReduceMotion) private var reduce
  @EnvironmentObject var model: Session
  let node: Server
  var group: Group? = nil
  var body: some View {
    let result = model.results[node.id] ?? ServerResult()
    let ip = result.ip ?? node.host
    let flag = Country.flag(ip)
    let selected =
      model.currentID == node.id && (group == nil || model.currentGroup?.id == group?.id)
    let failed = model.unreachable(node)
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 3) {
        Button {
          model.choose(node, in: group)
        } label: {
          HStack(spacing: 7) {
            ZStack {
              if selected {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.lemon)
              } else if !flag.isEmpty {
                Text(flag)
              } else {
                Image(systemName: "globe").foregroundStyle(.secondary)
              }
            }.font(.title3).frame(width: 22).contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 1) {
              Text(node.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                .foregroundStyle(selected ? Theme.lemon : Color.white.opacity(failed ? 0.68 : 0.95))
              HStack(spacing: 4) {
                Text(node.kind.uppercased()).font(.system(size: 10, weight: .semibold))
                  .foregroundStyle(.white.opacity(0.64))
                  .fixedSize()
                Text("·")
                Text(ip).monospacedDigit().lineLimit(1).truncationMode(.middle)
              }.font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!model.editable).help(node.title + " · " + ip)
        PingControl(node: node)
        StarButton(node: node)
        Button {
          withAnimation(reduce ? nil : .smooth(duration: 0.25)) { expanded.toggle() }
        } label: {
          Image(systemName: "chevron.down").font(.caption.weight(.medium)).rotationEffect(
            .degrees(expanded ? 180 : 0)
          )
          .frame(width: 22, height: 26).contentShape(Rectangle())
        }.buttonStyle(.plain)
          .foregroundStyle(.white.opacity(failed ? 0.2 : 0.58))
          .disabled(failed)
          .help(
            failed
              ? L("Retry ping to enable server tools.") : L("Check IP") + " · " + L("Speed test")
          )
          .accessibilityLabel(L(expanded ? "Collapse" : "Expand"))
          .popover(isPresented: $expanded) {
            VStack(alignment: .leading, spacing: 12) {
              Text(node.title).font(.headline).lineLimit(1)
              HStack(spacing: 10) {
                Button {
                  model.checkIP(node)
                } label: {
                  Label(
                    model.checking.contains(node.id)
                      ? "…"
                      : result.risk.map {
                        (result.viaPing0 ? "Ping0" : "Proxycheck") + " · \($0)/100"
                      }
                        ?? L(result.riskFailed ? "Retry check" : "Check IP"),
                    systemImage: "shield.lefthalf.filled")
                }.help(
                  model.library.ping0Key == nil
                    ? L("Free IP risk score via Proxycheck") : L("Check this server IP with Ping0.")
                )
                Spacer(minLength: 0)
                Button {
                  model.checkIP(node, web: true)
                } label: {
                  Label("Ping0", systemImage: "arrow.up.right.square")
                }.buttonStyle(.borderless).help(L("Open the Ping0 report in your browser"))
              }.buttonStyle(.bordered).controlSize(.small).tint(Theme.lemon)
                .disabled(!model.canCheckIP(node))
              SpeedRow(node: node)
              if let risk = result.risk {
                let low = risk <= (result.viaPing0 ? 50 : 33)
                let high = risk >= (result.viaPing0 ? 70 : 67)
                let color: Color = low ? .green : high ? .red : .orange
                HStack {
                  ProgressView(value: Double(risk), total: 100).tint(color)
                  Text(L(low ? "Low risk" : high ? "High risk" : "Elevated")).font(
                    .caption.weight(.medium)
                  )
                  .foregroundStyle(color)
                }
              } else if result.riskFailed {
                Text(L("Score unavailable. Check the IP or try again later.")).font(.caption)
                  .foregroundStyle(.secondary)
              }
            }.frame(width: 300).padding(16).preferredColorScheme(.dark)
          }
      }
    }.padding(.horizontal, 10).padding(.vertical, 7)
      .onChange(of: failed) { if failed { expanded = false } }
      .background(
        selected ? Theme.lemon.opacity(0.11) : hovering ? Color.white.opacity(0.12) : Theme.panel,
        in: RoundedRectangle(cornerRadius: 10)
      )
      .onHover { hovering = $0 }
      .animation(reduce ? nil : .easeOut(duration: 0.15), value: hovering)
      .animation(reduce ? nil : .smooth(duration: 0.25), value: selected)
      .overlay(
        RoundedRectangle(cornerRadius: 10).stroke(
          selected ? Theme.lemon.opacity(0.65) : Color.white.opacity(0.04),
          lineWidth: 1))
  }
}

struct SpeedRow: View {
  @Environment(\.accessibilityReduceMotion) private var reduce
  @EnvironmentObject var model: Session
  let node: Server
  private func rate(_ value: Double?, _ download: Bool) -> some View {
    let label =
      value.map {
        $0 < 0.1 ? "<0.1" : $0.formatted(.number.precision(.fractionLength($0 >= 100 ? 0 : 1)))
      } ?? "—"
    return Label(label, systemImage: download ? "arrow.down" : "arrow.up")
      .monospacedDigit().fontWeight(.semibold).foregroundStyle(
        download ? Theme.lemon : Color.primary
      )
      .accessibilityLabel(L(download ? "Download" : "Upload") + " " + label + " " + L("Mbps"))
  }
  var body: some View {
    let id = node.id
    let blocked = model.locked && (model.phase != .on || model.currentID != id)
    HStack(spacing: 8) {
      if model.speedID == id {
        ProgressView().controlSize(.small).tint(Theme.lemon)
        Text(L(model.speedPhase.rawValue)).foregroundStyle(Theme.lemon)
        Spacer()
        if let down = model.interimDown {
          rate(down, true)
          Text(L("Mbps")).foregroundStyle(.secondary)
        }
        Button(L("Stop")) { model.cancelSpeed() }.tint(Theme.lemon).disabled(
          model.speedPhase == .stopping)
      } else {
        Button {
          model.testSpeed(node)
        } label: {
          Label(L("Speed test"), systemImage: "speedometer")
            .fontWeight(.semibold).padding(.horizontal, 12).frame(height: 30)
            .foregroundStyle(.black).background(Theme.lemon, in: Capsule())
        }.buttonStyle(.plain).disabled(!model.canTestSpeed(node))
          .opacity(model.canTestSpeed(node) ? 1 : 0.4)
          .help(
            L(
              model.unreachable(node)
                ? "Retry ping to enable server tools."
                : blocked
                  ? "Firewall lock restricts tests to the active server."
                  : "Test via Cloudflare with a LibreSpeed fallback. Each attempt uses about 10 MB down and 3 MB up."
            ))
        Spacer(minLength: 0)
        if let result = model.speeds[id] {
          if result.down == nil && result.up == nil {
            Text(L("Test failed")).foregroundStyle(.red).help(
              L("Check this server’s connection and retry."))
          } else {
            rate(result.down, true)
            rate(result.up, false)
            Text(L("Mbps")).foregroundStyle(.secondary)
          }
        }
      }
    }.help(
      model.speeds[id]?.usedFallback == true ? "LibreSpeed · Clouvider, Amsterdam" : "Cloudflare"
    )
    .buttonStyle(.bordered).controlSize(.small).font(.callout).lineLimit(1).minimumScaleFactor(0.8)
    .animation(reduce ? nil : .smooth(duration: 0.28), value: model.speedID)
    .animation(reduce ? nil : .smooth(duration: 0.22), value: model.speedPhase.rawValue)
  }
}
