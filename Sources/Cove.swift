import AppKit
import SwiftUI

typealias LocalState<Value> = SwiftUI.State<Value>

@main struct Cove: App {
  @AppStorage("language") var language = "en"
  @StateObject private var model = Session()
  var body: some Scene {
    Window("Cove", id: "compact") {
      MainView().environmentObject(model).environment(\.locale, Locale(identifier: language)).id(
        language
      ).onAppear { model.firstLogin() }
        .frame(
          minWidth: 410, idealWidth: 448, maxWidth: 700, minHeight: 456, idealHeight: 496,
          maxHeight: 840
        )
        .onReceive(
          NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
        ) { _ in
          model.cancelSpeed()
          if let p = model.backend, p.isRunning { p.terminate() }
        }
    }.defaultSize(width: 448, height: 496).windowResizability(.contentSize).windowToolbarStyle(
      .unifiedCompact)
    MenuBarExtra("Cove", systemImage: model.phase == .on ? "shield.lefthalf.filled" : "shield") {
      Controls().environmentObject(model).id(language)
    }.menuBarExtraStyle(.window)
  }
}
struct MainView: View {
  @EnvironmentObject var model: Session
  @Environment(\.accessibilityReduceMotion) private var reduce
  private var draft: Rules { model.draft }
  @LocalState private var destination: Int?
  @LocalState private var prompt = false
  private var modified: Bool { draft != model.library.rules }
  func navigate(_ tab: Int) {
    if model.tab == 2 && modified && tab != 2 {
      destination = tab
      prompt = true
    } else {
      model.tab = tab
    }
  }
  func save() {
    model.apply()
    if !modified, let target = destination { model.tab = target }
    destination = nil
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Picker(L("View"), selection: Binding(get: { model.tab }, set: navigate)) {
          Text(L("Home")).tag(0)
          Text(L("Servers")).tag(1)
          Text(L("Routing")).tag(2)
        }.labelsHidden().pickerStyle(.segmented).controlSize(.large)
        Button {
          model.settings = true
        } label: {
          Image(systemName: "gearshape").font(.title3)
        }.buttonStyle(.plain).help(L("Settings"))
        Button {
          model.adding = true
        } label: {
          Image(systemName: "plus").fontWeight(.semibold).frame(width: 23, height: 24)
        }.buttonStyle(.borderedProminent).buttonBorderShape(.circle).help(L("Add servers"))
          .accessibilityLabel(
            L("Add servers")
          ).keyboardShortcut("n").disabled(
            !model.canEdit || model.speedID != nil || (model.tab == 2 && modified))
      }.padding(.horizontal, 18).padding(.vertical, 10)
      if let notice = model.connectionNotice {
        HStack(spacing: 7) {
          Image(
            systemName: model.outage.incident
              ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
          )
          .foregroundStyle(model.outage.incident ? Color.orange : .green)
          Text(notice).font(.callout)
          Spacer()
          Button {
            model.connectionNotice = nil
          } label: {
            Image(systemName: "xmark.circle.fill")
          }.buttonStyle(.plain)
        }.padding(.horizontal, 18).padding(.bottom, 6)
      }
      if model.locked {
        HStack {
          Label(L("Firewall lock requested"), systemImage: "lock.shield")
          Spacer()
          Button(L("Release…")) { model.confirmUnlock = true }.disabled(!model.canEdit)
        }.font(.callout).padding(.horizontal, 14).padding(.vertical, 7).background(
          .orange.opacity(0.13))
      }
      SwiftUI.Group {
        switch model.tab {
        case 1: ServerList()
        case 2: RouteEditor(rules: $model.draft, modified: modified, save: save)
        default:
          ViewThatFits(in: .vertical) {
            Dashboard()
            ScrollView { Dashboard() }
          }
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity)
    }
    .background(.regularMaterial)
    .animation(reduce ? nil : .easeOut(duration: 0.16), value: model.tab)
    .sheet(isPresented: $model.settings) { Preferences().environmentObject(model) }
    .alert(L("Save routing changes?"), isPresented: $prompt) {
      Button(L("Save")) { save() }
      Button(L("Discard"), role: .destructive) {
        model.draft = model.library.rules
        model.tab = destination ?? 0
        destination = nil
      }
      Button(L("Cancel"), role: .cancel) { destination = nil }
    }
    .sheet(isPresented: $model.adding) { ImportView().environmentObject(model) }
    .alert(
      L("Cove"),
      isPresented: Binding(
        get: { model.warning != nil && !model.adding }, set: { if !$0 { model.warning = nil } })
    ) {
      Button(L("OK")) { model.warning = nil }
    } message: {
      Text(L(model.warning ?? ""))
    }
    .alert(L("Lock network traffic?"), isPresented: $model.confirmLock) {
      Button(L("Cancel"), role: .cancel) {}
      Button(L("Lock and connect")) {
        if model.phase == .on { model.apply(confirmed: true) } else { model.start() }
      }
    } message: {
      Text(
        L(
          "This clears existing firewall connections on this Mac, including remote sessions. Direct traffic stays blocked after disconnect or quit until you release the lock or restart macOS. The tunnel server IP and port remain reachable."
        )
      )
    }
    .alert(L("Allow direct traffic again?"), isPresented: $model.confirmUnlock) {
      Button(L("Cancel"), role: .cancel) {}
      Button(L("Release lock")) { model.releaseLock() }
    } message: {
      Text(L("This removes Cove’s firewall rules. Apps can use the regular internet connection."))
    }
  }
}
struct Dashboard: View {
  @EnvironmentObject var model: Session
  @Environment(\.accessibilityReduceMotion) private var reduce
  @LocalState private var hover = false
  var body: some View {
    let active = model.phase == .on
    let changing = model.phase == .starting || model.phase == .stopping
    let server = model.library.server
    let rules = model.library.rules
    let tint: Color = active ? .mint : .blue
    VStack(spacing: 6) {
      Spacer(minLength: 0)
      Button {
        model.toggle()
      } label: {
        ZStack {
          Circle().fill(tint.opacity(0.09)).frame(width: 106, height: 106)
          Circle().stroke(tint.opacity(0.20), lineWidth: 1).frame(width: 94, height: 94)
          Circle().fill(
            LinearGradient(
              colors: active
                ? [.mint, .teal] : [Color(red: 0.19, green: 0.7, blue: 1), .blue, .indigo],
              startPoint: .topLeading, endPoint: .bottomTrailing)
          )
          .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))
          .frame(width: 80, height: 80).shadow(color: tint.opacity(0.29), radius: 12, y: 6)
          if changing {
            ProgressView().colorScheme(.dark)
          } else {
            Image(systemName: server == nil ? "plus" : "power").font(
              .system(size: 31, weight: .medium, design: .rounded)
            ).foregroundStyle(.white)
          }
        }.contentShape(Circle()).scaleEffect(hover && !reduce ? 1.04 : 1)
      }.buttonStyle(.plain).onHover { hover = $0 }.disabled(changing || model.busy)
        .animation(reduce ? nil : .spring(duration: 0.25), value: hover)
        .animation(reduce ? nil : .spring(duration: 0.35), value: active)
        .accessibilityLabel(L(server == nil ? "Add server" : active ? "Disconnect" : "Connect"))
      Text(L(server == nil ? "Add a server" : model.phase.rawValue)).font(
        .system(size: 21, weight: .semibold, design: .rounded))
      if active {
        Text(model.started, style: .timer).fixedSize().monospacedDigit().foregroundStyle(.secondary)
      } else {
        Text(
          L(
            server == nil
              ? "Import a subscription or paste a server link."
              : changing ? "Preparing your connection…" : "Press the power button to connect."
          )
        ).foregroundStyle(.secondary).font(.callout)
      }
      Stats()
      Spacer(minLength: 0)
      VStack(spacing: 0) {
        row("Server", server?.title ?? L("Add server"), "globe", .blue, 1)
        Menu {
          Modes()
        } label: {
          rowLabel(rules.mode.rawValue, nil, "point.3.connected.trianglepath.dotted", .indigo)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).disabled(!model.editable)
        row("Routing", rules.routingSummary, "arrow.triangle.branch", .teal, 2)
      }.background(.background.opacity(0.75), in: RoundedRectangle(cornerRadius: 15))
      if rules.mode != .tunnel {
        HStack(spacing: 5) {
          Text("127.0.0.1:\(rules.port.formatted(.number.grouping(.never)))").font(
            .system(.caption, design: .monospaced)
          ).textSelection(.enabled)
          Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("127.0.0.1:\(rules.port)", forType: .string)
          } label: {
            Image(systemName: "doc.on.doc")
          }.buttonStyle(.plain).help(L("Copy proxy address"))
        }.foregroundStyle(.secondary)
      }
      Text(buildLabel).font(.caption2).foregroundStyle(.secondary)
    }.padding(.horizontal, 20).padding(.bottom, 9)
      .background(
        RadialGradient(
          colors: [tint.opacity(0.12), .clear], center: UnitPoint(x: 0.5, y: 0.24), startRadius: 0,
          endRadius: 208))
  }
  func row(_ label: String, _ value: String, _ icon: String, _ color: Color, _ tab: Int)
    -> some View
  {
    Button {
      if tab == 1 && model.library.groups.isEmpty { model.adding = true } else { model.tab = tab }
    } label: {
      rowLabel(label, value, icon, color)
    }.buttonStyle(.plain)
  }
  func rowLabel(_ label: String, _ value: String?, _ icon: String, _ color: Color) -> some View {
    HStack(spacing: 10) {
      Image(systemName: icon).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
        .frame(width: 25, height: 25).background(
          color.gradient, in: RoundedRectangle(cornerRadius: 7))
      Text(L(label)).fixedSize()
      Spacer(minLength: 8)
      if let value {
        Text(value).lineLimit(1).minimumScaleFactor(label == "Routing" ? 0.8 : 1).truncationMode(
          .middle
        ).foregroundStyle(.secondary).help(value)
      }
      Image(systemName: value == nil ? "chevron.up.chevron.down" : "chevron.right").font(
        .caption.weight(.semibold)
      ).foregroundStyle(
        .tertiary)
    }.padding(.horizontal, 13).frame(height: 38).contentShape(Rectangle())
  }
}
struct ServerList: View {
  @EnvironmentObject var model: Session
  @LocalState private var search = ""
  @LocalState private var removal: Group?
  var body: some View {
    VStack {
      if model.library.groups.isEmpty {
        ContentUnavailableView {
          Label(L("No servers"), systemImage: "globe")
        } description: {
          Text(L("Import a subscription or paste an exported configuration."))
        } actions: {
          Button(L("Add servers")) { model.adding = true }.buttonStyle(.borderedProminent)
        }
      } else {
        TextField(L("Search servers"), text: $search).textFieldStyle(.roundedBorder).padding(
          .horizontal, 18)
        ScrollView {
          LazyVStack(spacing: 9) {
            ForEach(model.sections) { section in
              let folded = model.library.collapsedSections?.contains(section.id) == true
              let nodes = section.nodes.filter {
                search.isEmpty
                  || ($0.title + " " + $0.host + " " + $0.kind + " "
                    + (model.results[$0.id]?.ip ?? "")).localizedCaseInsensitiveContains(search)
              }
              if search.isEmpty || !nodes.isEmpty {
                HStack(spacing: 7) {
                  SectionTitle(section: section, searching: !search.isEmpty, count: nodes.count)
                  if let group = section.group {
                    if group.skipped > 0 {
                      Text(String(group.skipped) + " " + L("skipped")).foregroundStyle(.orange)
                    }
                    Spacer()
                    Button {
                      model.pingAll(group)
                    } label: {
                      if model.batch == group.id {
                        Label("\(model.progress)/\(model.total)", systemImage: "stop.circle")
                      } else {
                        Label(L("Ping All"), systemImage: "waveform.path.ecg")
                      }
                    }.fixedSize().help(
                      L(
                        model.batch == group.id
                          ? "Stop after current tests"
                          : model.locked
                            ? "Firewall lock restricts tests to the active server."
                            : "Test every server in this group")
                    )
                    .disabled(
                      model.batch != group.id
                        && (model.scanning || model.speedID != nil || model.batch != nil
                          || !model.editable
                          || model.locked
                          || group.servers.isEmpty || !model.probing.isEmpty
                          || !model.checking.isEmpty)
                    )
                    if let src = group.source {
                      Button {
                        model.add(src, name: group.name, remote: true, replace: group)
                      } label: {
                        Label(L("Refresh"), systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                      }.fixedSize().help(L("Refresh")).disabled(
                        !model.canEdit || model.batch != nil || model.speedID != nil)
                    }
                    Button {
                      removal = group
                    } label: {
                      Image(systemName: "trash")
                    }.help(L("Remove group")).disabled(
                      !model.canEdit || model.batch != nil || model.speedID != nil)
                  }
                }.buttonStyle(.borderless).padding(.top, 5)
                if !folded || !search.isEmpty {
                  if nodes.isEmpty && section.group?.servers.isEmpty == false {
                    Text(L("All servers are in Favorites.")).font(.caption).foregroundStyle(
                      .secondary)
                  }
                  ForEach(nodes) { node in
                    ServerCard(node: node)
                  }
                }
              }
            }
          }.padding(.horizontal, 17).padding(.bottom, 12)
        }
        if !model.canEdit {
          Text(L(model.busy ? "Updating…" : "Disconnect to import or remove servers.")).font(
            .caption
          ).foregroundStyle(.secondary).padding(.bottom, 7)
        }
      }
    }.alert(
      L("Remove this group?"),
      isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } })
    ) {
      Button(L("Cancel"), role: .cancel) {}
      Button(L("Remove"), role: .destructive) { if let g = removal { model.remove(g) } }
    } message: {
      Text(L(removal?.title ?? ""))
    }
  }
}
struct ImportView: View {
  @EnvironmentObject var model: Session
  @LocalState private var name = ""
  @LocalState private var input = ""
  @LocalState private var subscription = true
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(L("Add servers")).font(.title2.bold())
      Picker(L("Source"), selection: $subscription) {
        Text(L("Subscription")).tag(true)
        Text(L("Paste configuration")).tag(false)
      }.labelsHidden().pickerStyle(.segmented).onChange(of: subscription) { input = "" }
      TextField(L("Group name (optional)"), text: $name)
      if subscription {
        SecureField(L("HTTPS subscription or happ://add/ link"), text: $input)
        Text(
          L(
            "Happ compatibility uses a random device ID per provider. It may count as a new device."
          )
        ).font(.caption).foregroundStyle(.secondary)
      } else {
        TextEditor(text: $input).font(.system(.body, design: .monospaced)).frame(height: 130)
          .border(.quaternary)
        Text(
          L(
            "Paste links, Base64 or JSON. Cove imports individual outbounds and uses its own routing rules."
          )
        ).foregroundStyle(.secondary)
      }
      if let warning = model.warning { Text(L(warning)).foregroundStyle(.red) }
      HStack {
        if !subscription {
          Button(L("Choose file…")) {
            let panel = NSOpenPanel()
            if panel.runModal() == .OK, let url = panel.url {
              do { input = try String(contentsOf: url, encoding: .utf8) } catch {
                model.warning = "Choose a UTF-8 text or JSON file."
              }
            }
          }
        }
        Spacer()
        if model.busy { ProgressView().controlSize(.small) }
        Button(L("Cancel")) {
          model.warning = nil
          model.adding = false
        }.keyboardShortcut(.cancelAction)
        Button(L("Import")) {
          model.warning = nil
          model.add(input, name: name, remote: subscription)
        }.keyboardShortcut(.defaultAction).disabled(input.isEmpty)
      }
    }.disabled(model.busy).interactiveDismissDisabled(model.busy).padding(24).frame(width: 390)
  }
}
struct RouteEditor: View {
  @EnvironmentObject var model: Session
  @Binding var rules: Rules
  let modified: Bool
  let save: () -> Void
  @LocalState private var section = 0
  @LocalState private var query = ""
  @LocalState private var selectedOnly = false
  @LocalState private var apps: [InstalledApp]?
  @Environment(\.accessibilityReduceMotion) var reduce

  var body: some View {
    VStack(spacing: 10) {
      HStack {
        Menu {
          Modes()
        } label: {
          Label(L(rules.mode.rawValue), systemImage: "network")
        }.fixedSize().disabled(!model.editable)
        Spacer()
        if rules.locked {
          Label(L("Kill switch"), systemImage: "lock.fill").foregroundStyle(.secondary)
        } else {
          Picker(L("Routing policy"), selection: $rules.policy) {
            Text(L("Bypass")).tag(Policy.bypass)
            Text(L("Proxy only")).tag(Policy.only)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 190).disabled(!model.editable)
        }
      }.padding(.horizontal, 18)
      HStack(spacing: 18) {
        sectionButton(L("Apps"), rules.apps.count, 0)
        sectionButton(L("Domains"), rules.terms.count, 1)
        sectionButton(L("Options"), 0, 2)
        Spacer()
      }.padding(.horizontal, 20)
        .overlay(alignment: .bottom) { Divider() }
      if rules.locked && section != 2 {
        VStack(spacing: 10) {
          Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(.tint)
          Text(L("Exceptions suspended")).font(.headline)
          Text(L("Your saved rules resume when the kill switch is off.")).foregroundStyle(
            .secondary
          )
          .multilineTextAlignment(.center)
          Button(L("View options")) { section = 2 }
        }.padding().frame(maxHeight: .infinity)
      } else if section == 0 {
        appList
      } else if section == 1 {
        domains
      } else {
        options
      }
      Divider()
      HStack {
        if !model.editable {
          Text(L("Updating…")).foregroundStyle(.secondary)
        } else if section == 0 && !rules.apps.isEmpty && !rules.locked {
          Text(String(rules.apps.count) + " " + L("selected")).foregroundStyle(.secondary)
        }
        Spacer()
        if modified {
          Button(L("Revert")) {
            rules = model.library.rules
            selectedOnly = false
          }
        }
        Button(
          L(modified ? (model.phase == .on ? "Apply and reconnect" : "Apply changes") : "Done")
        ) {
          if modified { save() } else { model.tab = 0 }
        }.buttonStyle(.borderedProminent).disabled(modified && !model.editable).keyboardShortcut(
          "s")
      }.padding(.horizontal, 18).padding(.bottom, 13)
    }.padding(.top, 5)
      .task {
        let paths =
          rules.apps
          + NSWorkspace.shared.runningApplications.compactMap {
            $0.activationPolicy == .regular ? $0.bundleURL?.path : nil
          }
        apps = await Task.detached(priority: .userInitiated) { InstalledApp.scan(extra: paths) }
          .value
      }
  }

  func sectionButton(_ title: String, _ count: Int, _ index: Int) -> some View {
    Button {
      withAnimation(reduce ? nil : .easeOut(duration: 0.16)) { section = index }
    } label: {
      HStack(spacing: 4) {
        Text(L(title)).fontWeight(.medium)
        if count > 0 {
          Text(String(count)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
      }.frame(height: 32).foregroundStyle(section == index ? Color.accentColor : Color.secondary)
        .overlay(alignment: .bottom) {
          if section == index { Capsule().fill(Color.accentColor).frame(height: 2) }
        }
    }.buttonStyle(.plain)
  }

  @ViewBuilder var appList: some View {
    HStack(spacing: 8) {
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(L("Search apps"), text: $query).textFieldStyle(.plain)
        if !query.isEmpty {
          Button {
            query = ""
          } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
          }.buttonStyle(.plain).help(L("Clear search"))
        }
      }.padding(7).background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
      Toggle(L("Selected"), isOn: $selectedOnly).toggleStyle(.button).controlSize(.small)
    }.padding(.horizontal, 18)
    Text(
      L(
        rules.mode != .tunnel
          ? "Turning on an app selects TUN mode."
          : rules.policy == .bypass
            ? "Selected apps connect directly." : "Only selected apps and domains use the proxy."
      )
    )
    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 20)
    if let apps {
      let results = apps.filter {
        (!selectedOnly || rules.apps.contains($0.path))
          && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
      }
      if results.isEmpty {
        VStack(spacing: 8) {
          Text(L(selectedOnly && rules.apps.isEmpty ? "No apps selected" : "No matching apps"))
            .font(
              .headline)
          Button(L("Show all apps")) {
            query = ""
            selectedOnly = false
          }
        }.frame(maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(results) { app in
              AppSwitch(
                app: app,
                enabled: Binding(
                  get: { rules.apps.contains(app.path) },
                  set: { rules.setApp(app.path, enabled: $0) })
              ).disabled(!model.editable)
              if app.path != results.last?.path { Divider().padding(.leading, 50) }
            }
          }.background(.background.opacity(0.75), in: RoundedRectangle(cornerRadius: 13)).padding(
            .horizontal, 16)
        }
      }
    } else {
      ProgressView().frame(maxHeight: .infinity)
    }
  }
  var domains: some View {
    VStack(alignment: .leading, spacing: 9) {
      Text(L(rules.policy == .bypass ? "Bypass these destinations" : "Proxy these destinations"))
        .font(
          .headline)
      TextEditor(text: $rules.domains).font(.system(.body, design: .monospaced))
        .scrollContentBackground(.hidden).padding(8).background(
          .background, in: RoundedRectangle(cornerRadius: 10)
        ).disabled(!model.editable)
      Text(
        L(
          "Enter a domain, IP or CIDR per line. example.com includes subdomains. Use =example.com for an exact match."
        )
      ).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
    }.padding(.horizontal, 18)
  }
  var options: some View {
    Form {
      Section {
        if rules.mode == .tunnel {
          Toggle(L("Kill switch"), isOn: $rules.locked)
          Text(
            L(
              rules.locked
                ? "Exceptions are suspended. Uses Cloudflare DNS through the proxy and requires a numeric server IP. Release the firewall lock separately after disconnecting."
                : "Full routing uses Cloudflare DNS over the proxy. Selective routing uses the system resolver."
            )
          ).foregroundStyle(.secondary)
        } else {
          TextField(L("Local port"), value: $rules.port, format: .number.grouping(.never))
          Text(L(rules.mode.description)).foregroundStyle(.secondary)
        }
      }
      if !rules.locked {
        Section {
          Toggle(L("Bypass local networks"), isOn: $rules.local)
          if !rules.apps.isEmpty {
            Text(L("App rules require TUN. Turn off all app switches to change modes."))
              .foregroundStyle(.secondary)
          }
        }
      }
    }.formStyle(.grouped).toggleStyle(.switch).disabled(!model.editable)
  }
}
struct AppSwitch: View {
  let app: InstalledApp
  @Binding var enabled: Bool
  @LocalState private var icon: NSImage?
  var body: some View {
    Toggle(isOn: $enabled) {
      HStack(spacing: 10) {
        SwiftUI.Group {
          if let icon {
            Image(nsImage: icon).resizable()
          } else {
            Image(systemName: "app").resizable().foregroundStyle(.secondary)
          }
        }.frame(width: 26, height: 26)
        Text(app.name).lineLimit(1)
        Spacer()
      }
    }.toggleStyle(.switch).controlSize(.small).font(.body).padding(.horizontal, 13).frame(
      height: 41
    ).help(app.path)
      .onAppear { if icon == nil { icon = NSWorkspace.shared.icon(forFile: app.path) } }
  }
}
