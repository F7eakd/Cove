import AppKit
import SwiftUI

enum Theme {
  static let base = Color(red: 0.075, green: 0.082, blue: 0.085)
  static let panel = Color(red: 0.145, green: 0.152, blue: 0.155)
  static let lemon = Color(red: 1, green: 0.91, blue: 0.49)
}

extension View {
  func tile(_ color: Color = Theme.panel) -> some View {
    self.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(color, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
  }
}

struct Sidebar: View {
  @EnvironmentObject var model: Session
  let navigate: (Int) -> Void
  private func item(_ label: String, _ symbol: String, _ index: Int) -> some View {
    let selected = model.tab == index
    return Button {
      navigate(index)
    } label: {
      HStack(spacing: 7) {
        Image(systemName: symbol).frame(width: 18)
        Text(L(label)).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.82)
        Spacer(minLength: 0)
        if index == 3 {
          Text(String(model.library.subscriptions.count)).font(.caption.monospacedDigit())
        }
      }.padding(.horizontal, 12).frame(height: 37)
        .foregroundStyle(selected ? .black : Color.white.opacity(0.78))
        .background(selected ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
  private func control(_ label: String, _ binding: Binding<Bool>) -> some View {
    HStack(spacing: 4) {
      Text(L(label)).font(.system(size: 13, weight: .medium)).fixedSize(
        horizontal: false, vertical: true
      )
      .frame(maxWidth: .infinity, alignment: .leading)
      Toggle("", isOn: binding).labelsHidden().accessibilityLabel(L(label))
        .toggleStyle(.switch).controlSize(.small).tint(Theme.lemon).fixedSize()
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 9) {
        Image(systemName: "water.waves").foregroundStyle(Theme.lemon).font(
          .system(size: 24, weight: .bold))
        Text("Cove").font(.system(size: 23, weight: .bold, design: .rounded))
      }.padding(.leading, 10).padding(.bottom, 25)
      item("Home", "house", 0)
      item("Servers", "globe", 1)
      item("Subscriptions", "rectangle.stack", 3)
      item("Routing", "arrow.triangle.branch", 2)
      Spacer()
      VStack(alignment: .leading, spacing: 12) {
        control(
          "Kill switch",
          Binding(
            get: { model.library.rules.locked || model.locked }, set: model.setKillSwitch)
        )
        .disabled(!model.canChangeRouting)
        .help(L("The kill switch needs full TUN routing without exceptions."))
        Divider()
        control(
          "Bypass LAN",
          Binding(
            get: { !model.locked && model.library.rules.effective.local }, set: model.setBypass)
        )
        .disabled(!model.canChangeRouting || model.locked || model.library.rules.locked)
        .help(L("Bypass local networks"))
        Divider()
        control(
          "Auto switch", Binding(get: { model.automaticSwitch }, set: model.setAutomaticSwitch)
        )
        .help(
          L(
            model.notificationsBlocked && model.automaticSwitch
              ? "Enable Cove notifications in System Settings to receive alerts."
              : "After two failed checks, Cove alerts you and selects the fastest responding backup. With the kill switch, it uses previous pings."
          ))
      }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
      Button {
        model.settings = true
      } label: {
        Label(L("Settings"), systemImage: "gearshape").frame(
          maxWidth: .infinity, alignment: .leading
        )
        .padding(11).contentShape(Rectangle())
      }.buttonStyle(.plain)
      Text(buildLabel).font(.caption).foregroundStyle(.secondary).padding(.leading, 11)
    }.padding(.horizontal, 12).padding(.top, 18).padding(.bottom, 20)
      .frame(width: 186).background(Color(white: 0.118))
  }
}

struct Dashboard: View {
  @EnvironmentObject var model: Session
  var body: some View {
    GeometryReader { geo in
      let height = max(524, geo.size.height - 18)
      let bottom = min(320, max(238, height * 0.42))
      ScrollView {
        VStack(spacing: 14) {
          ConnectionHero().frame(height: height - bottom - 14)
          HStack(spacing: 14) {
            ActivityCard()
            TimelineView(.periodic(from: .now, by: 60)) { context in
              PlanCard(
                group: model.sessionOnlyServer == nil ? model.library.currentPlan : nil,
                now: context.date)
            }.frame(maxWidth: .infinity)
            QuickServers()
          }.frame(height: bottom)
        }.padding(.horizontal, 18).padding(.bottom, 18)
      }.scrollBounceBehavior(.basedOnSize)
    }
  }
}

private struct WorldMap: View {
  let code: String?
  let active: Bool
  @Environment(\.accessibilityReduceMotion) var reduce
  var body: some View {
    GeometryReader { geo in
      let dx = geo.size.width / CGFloat(Atlas.width)
      let dy = geo.size.height / CGFloat(Atlas.height)
      Canvas { context, _ in
        var land = Path()
        let radius = min(dx, dy) * 0.27
        for i in 0..<(Atlas.width * Atlas.height) where Atlas.land[i / 8] & (1 << (i % 8)) != 0 {
          let x = (CGFloat(i % Atlas.width) + 0.5) * dx
          let y = (CGFloat(i / Atlas.width) + 0.5) * dy
          land.addEllipse(
            in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        context.fill(land, with: .color(.white.opacity(0.19)))
      }.drawingGroup()
      if let code, let point = Atlas.markers[code] {
        let x = point.x * geo.size.width
        let y = point.y * geo.size.height
        if active {
          // The laptop symbol is a diagram endpoint, not a location estimate.
          let start = CGPoint(
            x: x < geo.size.width * 0.62 ? geo.size.width * 0.76 : geo.size.width * 0.36,
            y: geo.size.height * 0.74)
          Path { route in
            route.move(to: start)
            route.addQuadCurve(
              to: CGPoint(x: x, y: y),
              control: CGPoint(
                x: (start.x + x) / 2, y: max(4, min(start.y, y) - geo.size.height * 0.32)))
          }.stroke(
            Theme.lemon.opacity(0.84),
            style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [2, 6]))
          Image(systemName: "laptopcomputer").font(.body.weight(.medium)).padding(6)
            .background(Theme.panel, in: Circle()).position(start)
        }
        Circle().fill(Theme.lemon.opacity(0.18)).frame(width: 30, height: 30)
          .overlay(
            Circle().fill(Theme.lemon).frame(width: 10, height: 10).shadow(
              color: Theme.lemon, radius: 5)
          )
          .position(x: x, y: y)
        Text(Locale.current.localizedString(forRegionCode: code) ?? code)
          .font(.caption.weight(.semibold)).foregroundStyle(.black).lineLimit(1)
          .padding(.horizontal, 9).padding(.vertical, 4).background(Theme.lemon, in: Capsule())
          .position(x: min(geo.size.width - 60, max(60, x)), y: y + (point.y > 0.8 ? -27 : 27))
      }
    }.animation(reduce ? nil : .smooth(duration: 0.4), value: code)
      .opacity(active ? 1 : 0.76)
  }
}

private struct ConnectionHero: View {
  @Environment(\.accessibilityReduceMotion) private var reduce
  @EnvironmentObject var model: Session
  private var active: Bool { model.phase == .on }
  private var server: Server? { model.currentServer }
  private var address: String {
    model.exitAddress ?? server.flatMap { model.results[$0.id]?.ip ?? $0.host } ?? ""
  }
  private var changing: Bool { model.phase == .starting || model.phase == .stopping }
  private var action: String {
    L(server == nil ? "Open Subscriptions" : active ? "Disconnect" : "Connect")
  }
  var body: some View {
    let rules = model.library.rules
    let flag = Country.flag(address)
    GeometryReader { geo in
      ZStack(alignment: .topLeading) {
        WorldMap(code: Country.code(address), active: active)
          .frame(
            width: geo.size.width * 0.72, height: min(geo.size.width * 0.31, geo.size.height - 80)
          )
          .padding(.trailing, 12).padding(.top, 12).frame(maxWidth: .infinity, alignment: .trailing)
        LinearGradient(
          colors: [Theme.panel, Theme.panel.opacity(0.97), Theme.panel.opacity(0)],
          startPoint: .leading, endPoint: .trailing
        )
        .frame(width: geo.size.width * 0.50)
        VStack(alignment: .leading, spacing: 10) {
          HStack(spacing: 10) {
            if flag.isEmpty {
              Image(systemName: "globe.europe.africa.fill").font(.system(size: 35)).foregroundStyle(
                Theme.lemon)
            } else {
              Text(flag).font(.system(size: 40))
            }
            HStack(spacing: 5) {
              Circle().fill(active ? Theme.lemon : .secondary).frame(width: 6, height: 6)
              Text(L(model.phase.rawValue))
            }.font(.caption.weight(.semibold)).padding(.horizontal, 9).padding(.vertical, 5)
              .background(.white.opacity(0.09), in: Capsule())
            if active {
              Text(model.started, style: .timer).fixedSize().monospacedDigit().foregroundStyle(
                .secondary)
            }
          }
          Button {
            model.tab = server == nil ? 3 : 1
          } label: {
            Text(server?.title ?? L("No servers")).font(
              .system(size: min(54, geo.size.width * 0.061), weight: .semibold)
            )
            .tracking(-1.3).lineLimit(2).minimumScaleFactor(0.55).multilineTextAlignment(.leading)
            .frame(maxWidth: geo.size.width * 0.49, alignment: .leading)
          }.buttonStyle(.plain).help(server?.title ?? L("Open Subscriptions"))
          Text(
            server.map { $0.kind.uppercased() + "  ·  " + $0.host }
              ?? L("Press ⌘V to paste a subscription or server links.")
          )
          .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).frame(
            maxWidth: geo.size.width * 0.45, alignment: .leading)
          Spacer(minLength: 4)
          HStack(spacing: 12) {
            Button {
              model.toggle()
            } label: {
              HStack(spacing: 11) {
                Image(systemName: server == nil ? "rectangle.stack" : "power").font(.title3.bold())
                Text(action).fontWeight(.semibold)
              }.foregroundStyle(.black).padding(.horizontal, 19).frame(height: 44).background(
                Theme.lemon, in: Capsule())
            }.buttonStyle(.plain).disabled(
              changing || model.busy || (server == nil && !model.canImport))
            Menu {
              Modes()
            } label: {
              Text(L(rules.mode.title)).lineLimit(1).contentTransition(.opacity)
            }
            .menuStyle(.borderlessButton).fixedSize().disabled(!model.canChangeRouting)
            .padding(.horizontal, 12).frame(height: 40).background(
              .white.opacity(0.07), in: Capsule())
            Spacer()
            if let node = server { PingControl(node: node) }
            Divider().frame(height: 24)
            VStack(alignment: .leading, spacing: 3) {
              Text(L("Exit IP")).font(.caption).foregroundStyle(.secondary)
              Text(model.exitAddress ?? "—").monospacedDigit().textSelection(.enabled).lineLimit(1)
                .truncationMode(.middle)
            }.frame(minWidth: 84).help(model.exitAddress ?? L("Exit IP"))
            if rules.mode != .tunnel {
              Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("127.0.0.1:\(rules.port)", forType: .string)
              } label: {
                Image(systemName: "doc.on.doc")
              }.buttonStyle(.plain)
                .help(L("Copy proxy address") + " · 127.0.0.1:\(rules.port)")
            }
          }
        }.padding(23)
      }
    }.background(Theme.panel).clipShape(RoundedRectangle(cornerRadius: 20))
      .animation(reduce ? nil : .smooth(duration: 0.30), value: model.currentID)
      .animation(reduce ? nil : .smooth(duration: 0.24), value: model.phase.rawValue)
      .animation(reduce ? nil : .smooth(duration: 0.24), value: rules.mode)
  }
}

private struct ActivityCard: View {
  @EnvironmentObject var model: Session
  @LocalState private var showSpeed = false
  @LocalState private var rates: [Double] = []
  @LocalState private var previous: (Traffic, Date)?
  private func total(_ label: String, _ amount: Int64?) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(amount.map(Traffic.format) ?? "—").font(.system(size: 21, weight: .medium)).lineLimit(1)
        .minimumScaleFactor(0.55)
      Text(L(label)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
    }.padding(9).frame(maxWidth: .infinity, alignment: .leading).background(
      .white.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(L("Session traffic")).font(.headline)
        Spacer()
        if let node = model.currentServer {
          Button {
            showSpeed.toggle()
          } label: {
            Image(systemName: "speedometer").font(.body.weight(.semibold))
              .foregroundStyle(model.speedID == node.id ? Color.black : Theme.lemon)
              .frame(width: 30, height: 26)
              .background(
                model.speedID == node.id ? Theme.lemon : Theme.lemon.opacity(0.12), in: Capsule()
              )
              .contentShape(Capsule())
          }.buttonStyle(.plain)
            .disabled(model.unreachable(node))
            .opacity(model.unreachable(node) ? 0.35 : 1)
            .help(L(model.unreachable(node) ? "Retry ping to enable server tools." : "Speed test"))
            .accessibilityLabel(L("Speed test"))
            .popover(isPresented: $showSpeed) {
              VStack(alignment: .leading, spacing: 12) {
                Text(node.title).font(.headline).lineLimit(1)
                SpeedRow(node: node)
              }.frame(width: 300).padding().preferredColorScheme(.dark)
            }
        }
      }
      HStack(spacing: 6) {
        total("Downloaded", model.traffic?.down)
        total("Uploaded", model.traffic?.up)
      }
      Canvas { context, size in
        let peak = max(1, rates.max() ?? 1)
        let step = size.width / 36
        for i in 0..<36 {
          let index = i + rates.count - 36
          let height = index >= 0 ? max(2, size.height * rates[index] / peak) : 2
          let x = step * CGFloat(i)
          context.fill(
            Path(
              roundedRect: CGRect(x: x, y: 0, width: step * 0.55, height: size.height),
              cornerRadius: 2), with: .color(.white.opacity(0.045)))
          context.fill(
            Path(
              roundedRect: CGRect(
                x: x, y: size.height - height, width: step * 0.55, height: height), cornerRadius: 2),
            with: .color(index < 0 ? .gray : Theme.lemon))
        }
      }
      HStack {
        Text(L("Transfer rate"))
        Spacer()
        Text(rates.last.map { Traffic.format(Int64(min($0, 1e18))) + "/s" } ?? "—")
          .monospacedDigit()
      }.foregroundStyle(.secondary).font(.caption)
    }.tile().task(id: "\(model.serial)-\(model.phase.rawValue)") {
      rates = []
      previous = nil
      guard model.phase == .on else { return }
      while !Task.isCancelled {
        await model.sample()
        guard !Task.isCancelled else { break }
        if let current = model.traffic {
          let now = Date()
          if let (old, date) = previous {
            let bytes =
              max(0, Double(current.down) - Double(old.down))
              + max(0, Double(current.up) - Double(old.up))
            rates = Array((rates + [bytes / max(0.01, now.timeIntervalSince(date))]).suffix(36))
          }
          previous = (current, now)
        }
        try? await Task.sleep(for: .seconds(2))
      }
    }
  }
}

private struct QuickServers: View {
  @EnvironmentObject var model: Session
  @Environment(\.accessibilityReduceMotion) private var reduce
  private var group: Group? { model.currentGroup }
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack {
        Text(L("Quick switch")).font(.headline)
        Spacer()
        if let group {
          let running = model.batch == group.id
          Button {
            model.pingAll(group)
          } label: {
            Image(systemName: running ? "stop.circle.fill" : "waveform.path.ecg")
              .foregroundStyle(Theme.lemon).frame(width: 24, height: 22)
          }.buttonStyle(.plain).disabled(!running && !model.canPingGroup)
            .help(L(running ? "Stop after current tests" : "Ping group"))
            .accessibilityLabel(L(running ? "Stop after current tests" : "Ping group"))
        }
        Button {
          model.tab = 1
        } label: {
          Image(systemName: "arrow.up.right").foregroundStyle(.secondary)
        }.buttonStyle(.plain).accessibilityLabel(L("Servers"))
      }
      if let group {
        Text(group.title).font(.callout).foregroundStyle(.secondary).lineLimit(1)
          .truncationMode(.middle).help(group.title)
        let nodes = model.quickServers(in: group)
        ScrollView {
          LazyVStack(spacing: 2) {
            ForEach(Array(nodes.enumerated()), id: \.element.id) { index, node in
              row(node, rank: index + 1, group: group)
            }
          }.animation(reduce ? nil : .smooth(duration: 0.32), value: nodes.map(\.id))
        }.scrollBounceBehavior(.basedOnSize).id(group.id)
      } else if model.sessionOnlyServer != nil {
        Spacer()
        Text(L("This server is connected for this session only.")).foregroundStyle(.secondary)
        Button(L("Servers")) { model.tab = 1 }.buttonStyle(.plain).foregroundStyle(Theme.lemon)
        Spacer()
      } else {
        Spacer()
        Text(L("Servers from your active group will appear here.")).foregroundStyle(.secondary)
        Spacer()
      }
    }.tile()
      .animation(reduce ? nil : .smooth(duration: 0.26), value: group?.id)
  }
  private func row(_ node: Server, rank: Int, group: Group) -> some View {
    let selected = model.currentID == node.id
    let result = model.results[node.id] ?? ServerResult()
    let pending = model.probing.contains(node.id)
    let flag = Country.flag(result.ip ?? node.host)
    return Button {
      model.choose(node, in: group)
    } label: {
      HStack(spacing: 6) {
        Text(!pending && result.latency != nil ? String(rank) : "–")
          .font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(minWidth: 14)
          .contentTransition(.numericText())
        if !flag.isEmpty { Text(flag) }
        Text(node.title).font(.callout.weight(.medium)).lineLimit(1)
        Spacer(minLength: 0)
        if selected {
          Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Theme.lemon)
        }
        Text(
          pending
            ? "…"
            : result.latency.map { ($0 == 0 ? "<1" : String($0)) + " " + L("ms") }
              ?? (result.pingFailed ? L("No reply") : "—")
        )
        .font(.caption.monospacedDigit()).fixedSize().contentTransition(.numericText())
        .foregroundStyle(
          pending || result.latency == nil && !result.pingFailed
            ? Color.secondary : ServerColor.latency(result))
      }.padding(.horizontal, 4).frame(height: 33)
        .background(
          selected ? Theme.lemon.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 8)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(!model.editable).help(node.title + " · " + node.host)
  }
}

private func planBytes(_ n: Int64?) -> String {
  guard let n else { return "—" }
  return n == 0 ? "0 B" : Traffic.format(n)
}

private struct UsageRefresh: View {
  @EnvironmentObject var model: Session
  let group: Group
  var body: some View {
    Button {
      model.updateUsage(group)
    } label: {
      if model.refreshingPlan == group.id {
        ProgressView().controlSize(.small)
      } else {
        Image(systemName: "arrow.clockwise").frame(width: 22, height: 22)
      }
    }.buttonStyle(.plain).disabled(model.refreshingPlan != nil || model.importing)
      .help(L("Refresh usage")).accessibilityLabel(L("Refresh usage"))
  }
}

private struct PlanCard: View {
  @EnvironmentObject var model: Session
  let group: Group?
  let now: Date
  private func line(_ label: String, _ value: String) -> some View {
    HStack {
      Text(L(label)).opacity(0.72)
      Spacer(minLength: 4)
      Text(value).fontWeight(.semibold)
    }.font(.callout).lineLimit(1).minimumScaleFactor(0.72)
  }
  var body: some View {
    let usage = group?.usage
    VStack(alignment: .leading, spacing: 9) {
      HStack {
        Button {
          model.tab = 3
        } label: {
          HStack {
            Text(group?.title ?? L("Subscriptions")).font(.headline).lineLimit(1)
            Image(systemName: "arrow.up.right").font(.caption)
          }
        }.buttonStyle(.plain)
        Spacer(minLength: 0)
        if let group { UsageRefresh(group: group) }
      }
      if group != nil {
        Text(planBytes(usage?.used)).font(.system(size: 34, weight: .medium)).tracking(-1)
          .lineLimit(1).minimumScaleFactor(0.62)
        HStack(spacing: 5) {
          Text(L("Traffic used"))
          Spacer(minLength: 0)
          if let usage {
            Text(
              now.timeIntervalSince(usage.reported) < 60
                ? L("Just now")
                : usage.reported.formatted(
                  .relative(presentation: .numeric, unitsStyle: .abbreviated))
            ).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
          }
        }.font(.callout).opacity(0.75)
        if let used = usage?.used, let total = usage?.total, total > 0 {
          ProgressView(value: min(1, Double(used) / Double(total))).tint(.black).controlSize(.small)
        }
        Spacer(minLength: 0)
        if let usage {
          line("Remaining", usage.total == 0 ? L("Unlimited") : planBytes(usage.remaining))
          line(
            "Days left", usage.daysLeft(at: now).map { $0 == 0 ? L("Expired") : String($0) } ?? "—")
          line("Expires", usage.expires?.formatted(date: .abbreviated, time: .omitted) ?? "—")
        } else if let group {
          Button {
            model.updateUsage(group)
          } label: {
            Label(L("Refresh usage"), systemImage: "arrow.clockwise")
          }
          .buttonStyle(.plain).disabled(model.refreshingPlan != nil || model.importing)
        }
      } else {
        Spacer()
        Image(systemName: "rectangle.stack.badge.plus").font(.largeTitle)
        Text(L(model.library.subscriptions.isEmpty ? "No subscriptions" : "No active subscription"))
          .font(.title2.weight(.medium))
        Spacer()
        Button(L("Open Subscriptions")) { model.tab = 3 }.buttonStyle(.plain).fontWeight(.semibold)
      }
    }.foregroundStyle(.black).tile(Theme.lemon)
      .help(usage.map { L("Updated") + " " + $0.reported.formatted() } ?? L("Subscription"))
  }
}

struct SubscriptionList: View {
  @Environment(\.accessibilityReduceMotion) private var reduce
  @EnvironmentObject var model: Session
  var body: some View {
    VStack(spacing: 12) {
      HStack(alignment: .top, spacing: 14) {
        Image(systemName: "doc.on.clipboard").font(.title2.weight(.medium))
          .foregroundStyle(Theme.lemon).frame(width: 40, height: 40)
          .background(Theme.lemon.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        VStack(alignment: .leading, spacing: 6) {
          Text(L("Paste anywhere in Cove")).font(.headline)
          Text(
            L(
              "Press ⌘V outside a text field. Cove automatically recognizes subscription URLs, server links, Base64 and JSON."
            )
          ).foregroundStyle(.secondary)
          Text(
            L(
              "Imported servers appear in Servers. Paste the same subscription URL again to refresh it."
            )
          ).foregroundStyle(.secondary)
        }.lineSpacing(2).fixedSize(horizontal: false, vertical: true)
      }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 18)).padding(.horizontal, 18)
      if model.library.subscriptions.isEmpty {
        ContentUnavailableView {
          Label(L("No subscriptions"), systemImage: "rectangle.stack")
        } description: {
          Text(L("Traffic usage and days left appear here when your provider shares them."))
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        TimelineView(.periodic(from: .now, by: 60)) { context in
          ScrollView {
            LazyVStack(spacing: 12) {
              ForEach(model.library.subscriptions) { group in
                let usage = group.usage
                VStack(alignment: .leading, spacing: 16) {
                  HStack {
                    Text(group.title).font(.title2.bold()).lineLimit(1)
                    Text(String(group.servers.count) + " " + L("Servers")).foregroundStyle(
                      .secondary)
                    Spacer()
                    if let usage {
                      Text(L("Updated") + " " + usage.reported.formatted()).font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    if model.currentGroup?.id == group.id {
                      Text(L(model.phase == .on ? "Active" : "Selected")).font(
                        .caption.weight(.medium)
                      )
                      .foregroundStyle(Theme.lemon).padding(.horizontal, 8).padding(.vertical, 4)
                      .background(Theme.lemon.opacity(0.12), in: Capsule())
                    }
                    UsageRefresh(group: group)
                    Button(role: .destructive) {
                      model.removal = group
                    } label: {
                      Image(systemName: "trash").font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color(red: 1, green: 0.50, blue: 0.47)).frame(
                          width: 30, height: 30
                        )
                        .background(.red.opacity(0.11), in: Circle())
                    }.buttonStyle(.plain).disabled(!model.canManageGroups)
                      .help(L("Remove subscription")).accessibilityLabel(L("Remove subscription"))
                  }
                  if let usage {
                    HStack(alignment: .top, spacing: 10) {
                      metric("Traffic used", planBytes(usage.used))
                      metric(
                        "Allowance", usage.total == 0 ? L("Unlimited") : planBytes(usage.total))
                      metric(
                        "Remaining", usage.total == 0 ? L("Unlimited") : planBytes(usage.remaining))
                      metric(
                        "Days left",
                        usage.daysLeft(at: context.date).map { $0 == 0 ? L("Expired") : String($0) }
                          ?? "—")
                      metric(
                        "Expires",
                        usage.expires?.formatted(date: .abbreviated, time: .omitted) ?? "—"
                      )
                    }
                    if let used = usage.used, let total = usage.total, total > 0 {
                      ProgressView(value: min(1, Double(used) / Double(total)))
                    }
                    Text(
                      L("Downloaded") + "  " + planBytes(usage.download) + "     " + L("Uploaded")
                        + "  " + planBytes(usage.upload)
                    ).foregroundStyle(.secondary)
                  } else {
                    Button(L("Refresh usage")) { model.updateUsage(group) }.disabled(
                      model.refreshingPlan != nil || model.importing)
                  }
                }.tile().transition(.opacity.combined(with: .scale(scale: reduce ? 1 : 0.98)))
              }
            }.animation(
              reduce ? nil : .smooth(duration: 0.3), value: model.library.subscriptions.map(\.id)
            ).padding(.horizontal, 18).padding(.bottom, 18)
          }
        }
      }
    }
  }
  private func metric(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(L(label)).font(.caption).foregroundStyle(.secondary)
      Text(value).font(.title3.weight(.medium)).lineLimit(1).minimumScaleFactor(0.68)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
