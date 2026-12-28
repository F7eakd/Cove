import AppKit
import SwiftUI

typealias LocalState<Value> = SwiftUI.State<Value>

@main struct Cove: App {
  @AppStorage("language") var language = "en"
  @AppStorage("dockIcon") private var dockIcon = CoveIcon.dark
  @StateObject private var model = Session()
  var body: some Scene {
    Window("Cove", id: "compact") {
      MainView().environmentObject(model).environment(\.locale, Locale(identifier: language)).id(
        language
      ).onAppear { model.firstLogin() }
        .onChange(of: dockIcon, initial: true) { _, icon in NSApp.applicationIconImage = icon.image
        }
        .frame(
          minWidth: 910, idealWidth: 1080, minHeight: 630, idealHeight: 720
        )
        .onReceive(
          NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
        ) { _ in
          model.cancelSpeed()
          if let p = model.backend, p.isRunning { p.terminate() }
        }
    }.defaultSize(width: 1080, height: 720).windowResizability(.contentMinSize).windowStyle(
      .hiddenTitleBar)
    MenuBarExtra {
      Controls().environmentObject(model).id(language)
    } label: {
      Image(nsImage: CoveIcon.menu(model.phase))
    }.menuBarExtraStyle(.window)
  }
}
// Scope the shortcut to Cove's main window. Editors keep native text paste.
private struct PasteShortcut: NSViewRepresentable {
  let action: () -> Void
  final class Listener: NSView {
    var monitor: Any?
    var action: (() -> Void)?
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if let monitor {
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
      }
      guard window != nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
        guard let self, let window = self.window, window.isKeyWindow,
          window.attachedSheet == nil,
          event.modifierFlags.intersection([.command, .option, .shift, .control]) == .command,
          event.charactersIgnoringModifiers?.lowercased() == "v",
          (window.firstResponder as? NSTextView)?.isEditable != true
        else { return event }
        if !event.isARepeat { self.action?() }
        return nil
      }
    }
    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
  }
  func makeNSView(context: Context) -> Listener { Listener() }
  func updateNSView(_ view: Listener, context: Context) { view.action = action }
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
    HStack(spacing: 0) {
      Sidebar(navigate: navigate)
      VStack(spacing: 0) {
        HStack(spacing: 12) {
          Text(L(["Home", "Servers", "Routing", "Subscriptions"][model.tab]))
            .font(.system(size: 22, weight: .semibold))
          Spacer()
          if model.tab == 3 {
            Button {
              model.pasteServers()
            } label: {
              HStack(spacing: 8) {
                Label(L("Paste"), systemImage: "doc.on.clipboard")
                Text("⌘V").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                  .padding(.horizontal, 5).padding(.vertical, 2)
                  .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
              }.padding(.leading, 14).padding(.trailing, 9).frame(height: 32)
                .background(.white.opacity(0.08), in: Capsule())
            }.buttonStyle(.plain).disabled(!model.canManageGroups)
            Button {
              model.adding = true
            } label: {
              Label(L("Add Subscription"), systemImage: "plus").fontWeight(.semibold)
                .padding(.horizontal, 14).frame(height: 32).foregroundStyle(.black).background(
                  .white, in: Capsule())
            }.buttonStyle(.plain).keyboardShortcut("n").disabled(!model.canManageGroups)
          }
        }.padding(.horizontal, 20).frame(height: 68)
        if model.importing && !model.adding {
          HStack {
            ProgressView().controlSize(.small)
            Text(L("Updating…")).font(.callout)
          }.padding(.bottom, 6)
        }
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
            Button(L("Release…")) { model.confirmUnlock = true }.disabled(!model.canChangeRouting)
          }.font(.callout).padding(.horizontal, 14).padding(.vertical, 7).background(
            .orange.opacity(0.13))
        }
        SwiftUI.Group {
          switch model.tab {
          case 1: ServerList()
          case 2: RouteEditor(rules: $model.draft, modified: modified, save: save)
          case 3: SubscriptionList()
          default: Dashboard()
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity)
      }
    }
    .preferredColorScheme(.dark)
    .tint(Theme.lemon)
    .background(PasteShortcut { model.pasteServers() })
    .background(Theme.base)
    .animation(reduce ? nil : .smooth(duration: 0.24), value: model.tab)
    .sheet(isPresented: $model.settings) { Preferences().environmentObject(model) }
    .alert(
      L(model.removal?.source == nil ? "Remove this group?" : "Remove subscription?"),
      isPresented: Binding(get: { model.removal != nil }, set: { if !$0 { model.removal = nil } }),
      presenting: model.removal
    ) { group in
      Button(L("Cancel"), role: .cancel) {}
      Button(L("Remove"), role: .destructive) { model.remove(group) }
    } message: { group in
      Text(
        group.title + "\n"
          + L(
            model.phase == .on && model.currentGroup?.id == group.id
              ? "The current connection will continue until you disconnect or switch servers."
              : "This removes the group and its servers from Cove."))
    }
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
      Button(L("Cancel"), role: .cancel) { model.cancelLock() }
      Button(L("Lock and connect")) { model.confirmEnableLock() }
    } message: {
      Text(
        L(
          "This clears existing firewall connections on this Mac, including remote sessions. Direct traffic stays blocked after disconnect or quit until you release the lock or restart macOS. The tunnel server IP and port remain reachable."
        )
      )
    }
    .alert(
      L("Change connection mode?"),
      isPresented: Binding(
        get: { model.pendingMode != nil }, set: { if !$0 { model.pendingMode = nil } }),
      presenting: model.pendingMode
    ) { mode in
      Button(L("Cancel"), role: .cancel) {}
      Button(L(mode.title), role: model.locked || model.library.rules.locked ? .destructive : nil) {
        model.switchMode(mode)
      }
    } message: { mode in
      Text(
        [
          model.locked || model.library.rules.locked
            ? L("This turns off the kill switch and allows direct traffic.") : "",
          !model.library.rules.apps.isEmpty
            ? L(
              "App rules pause until you return to TUN. Without domain rules, all proxy requests use the server."
            ) : "",
          L(mode.description), model.phase == .on ? L("Applying will reconnect Cove.") : "",
        ].filter { !$0.isEmpty }.joined(separator: " "))
    }
    .alert(L("Allow direct traffic again?"), isPresented: $model.confirmUnlock) {
      Button(L("Cancel"), role: .cancel) {}
      Button(L("Release lock")) { model.confirmDisableLock() }
    } message: {
      Text(L("This removes Cove’s firewall rules. Apps can use the regular internet connection."))
    }
  }
}
struct ServerList: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EnvironmentObject var model: Session
  @LocalState private var search = ""
  @FocusState private var listFocused: Bool
  @LocalState private var hideFailed = false
  private func filtered(_ nodes: [Server]) -> [Server] {
    let visible = hideFailed ? nodes.filter { !model.unreachable($0) } : nodes
    guard !search.isEmpty else { return visible }
    return visible.filter {
      ($0.title + " " + $0.host + " " + $0.kind + " "
        + (model.results[$0.id]?.ip ?? "")).localizedCaseInsensitiveContains(search)
    }
  }
  private func grid(_ nodes: [Server], group: Group?) -> some View {
    LazyVGrid(
      columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 2),
      spacing: 6
    ) {
      ForEach(nodes) { node in
        ServerCard(node: node, group: group)
          .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.97)))
      }
    }
    .animation(reduceMotion ? nil : .smooth(duration: 0.30), value: nodes.map(\.id))
  }
  private func pingButton(_ group: Group?) -> some View {
    let running = model.batch == (group?.id ?? model.allServersID)
    let primary = group == nil
    return Button {
      model.pingAll(group)
    } label: {
      HStack(spacing: 6) {
        Image(systemName: running ? "stop.circle.fill" : "waveform.path.ecg")
        if running {
          Text("\(model.progress)/\(model.total)").monospacedDigit().contentTransition(
            .numericText())
        } else {
          Text(L(primary ? "Ping All" : "Ping group"))
        }
      }.font(.system(size: primary ? 13 : 12, weight: .semibold))
        .foregroundStyle(primary ? Color.black : Theme.lemon)
        .padding(.horizontal, primary ? 16 : 11).frame(height: primary ? 34 : 28)
        .background(primary ? Theme.lemon : Theme.lemon.opacity(0.10), in: Capsule())
        .contentShape(Capsule())
    }.fixedSize().buttonStyle(.plain)
      .opacity(!running && (!model.canPingGroup || group?.servers.isEmpty == true) ? 0.42 : 1)
      .help(
        L(
          running
            ? "Stop after current tests"
            : model.locked
              ? "Firewall lock restricts tests to the active server."
              : group == nil ? "Rank all servers by latency" : "Test every server in this group")
      )
      .disabled(!running && (!model.canPingGroup || group?.servers.isEmpty == true))
  }
  var body: some View {
    VStack {
      if model.library.groups.isEmpty {
        ContentUnavailableView {
          Label(L("No servers"), systemImage: "globe")
        } description: {
          Text(L("Press ⌘V to paste a subscription or server links."))
        } actions: {
          Button(L("Open Subscriptions")) { model.tab = 3 }.buttonStyle(.borderedProminent)
        }
      } else {
        HStack(spacing: 10) {
          HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L("Search servers"), text: $search).textFieldStyle(.plain).font(.body)
            if !search.isEmpty {
              Button {
                search = ""
              } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
              }
              .buttonStyle(.plain).help(L("Clear search"))
            }
          }.padding(.horizontal, 13).frame(height: 34)
            .background(Theme.panel, in: Capsule())
          Button {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.24)) { hideFailed.toggle() }
          } label: {
            Label(
              L("Hide unreachable"),
              systemImage: hideFailed
                ? "checkmark.circle.fill" : "line.3.horizontal.decrease.circle"
            )
            .font(.callout.weight(.medium)).foregroundStyle(
              hideFailed ? Theme.lemon : Color.white.opacity(0.8)
            )
            .padding(.horizontal, 13).frame(height: 34)
            .background(hideFailed ? Theme.lemon.opacity(0.12) : Theme.panel, in: Capsule())
          }.buttonStyle(.plain).accessibilityValue(L(hideFailed ? "On" : "Off"))
          pingButton(nil)
        }.padding(.horizontal, 18)
        ScrollViewReader { reader in
          ScrollView {
            LazyVStack(spacing: 4) {
              Color.clear.frame(height: 0).id("top")
              let sections = model.sections.map {
                ServerSection(group: $0.group, nodes: filtered($0.nodes))
              }
              if (!search.isEmpty || hideFailed) && sections.allSatisfy({ $0.nodes.isEmpty }) {
                ContentUnavailableView {
                  Label(L("No matching servers"), systemImage: "magnifyingglass")
                } actions: {
                  Button(L("Show all servers")) {
                    search = ""
                    hideFailed = false
                  }
                }.padding(.top, 48)
              }
              ForEach(sections) { section in
                let folded = model.library.collapsedSections?.contains(section.id) == true
                let nodes = section.nodes
                if (search.isEmpty && !hideFailed) || !nodes.isEmpty {
                  HStack(spacing: 7) {
                    SectionTitle(section: section, searching: !search.isEmpty, count: nodes.count)
                    if let group = section.group {
                      if group.skipped > 0 {
                        Text(String(group.skipped) + " " + L("skipped")).foregroundStyle(.orange)
                      }
                      Spacer()
                      pingButton(group)
                      if let src = group.source {
                        Button {
                          model.add(src, name: group.name, mode: .subscription, replace: group)
                        } label: {
                          Image(systemName: "arrow.clockwise").foregroundStyle(.white.opacity(0.8))
                            .frame(width: 28, height: 28).background(
                              .white.opacity(0.07), in: Circle())
                        }.fixedSize().help(L("Refresh")).disabled(
                          !model.canManageGroups)
                      }
                      Button {
                        model.removal = group
                      } label: {
                        Image(systemName: "trash").foregroundStyle(ServerColor.coral)
                          .frame(width: 28, height: 28).background(.red.opacity(0.10), in: Circle())
                      }.help(L("Remove group")).disabled(
                        !model.canManageGroups)
                    }
                  }.buttonStyle(.plain).padding(.top, 9).padding(.bottom, 3).id(section.id)
                  if !folded || !search.isEmpty {
                    if nodes.isEmpty && section.group?.servers.isEmpty == false {
                      Text(L("All servers are in Favorites.")).font(.caption).foregroundStyle(
                        .secondary)
                    }
                    grid(nodes, group: section.group)
                  }
                }
              }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: model.rankRevision)
            .padding(.horizontal, 17).padding(.bottom, 12)
          }
          .focusable().focusEffectDisabled().focused($listFocused).defaultFocus($listFocused, true)
          .onChange(of: model.importedID) { _, id in
            guard let id else { return }
            search = ""
            hideFailed = false
            model.importedID = nil
            DispatchQueue.main.async { reader.scrollTo(id.uuidString, anchor: .top) }
          }
          .onChange(of: model.batch) { _, current in
            guard let current else { return }
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
              reader.scrollTo(
                current == model.allServersID ? "top" : current.uuidString, anchor: .top)
            }
          }
        }
      }
    }
  }
}
struct ImportView: View {
  @EnvironmentObject var model: Session
  @LocalState private var name = ""
  @LocalState private var input = ""
  @LocalState private var mode = ImportMode.automatic
  @FocusState private var editing: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(L("Add Subscription")).font(.title2.bold())
      Picker(L("Source"), selection: $mode) {
        Text(L("Automatic")).tag(ImportMode.automatic)
        Text(L("Subscription")).tag(ImportMode.subscription)
        Text(L("Paste configuration")).tag(ImportMode.configuration)
      }.labelsHidden().pickerStyle(.menu)
      TextField(L("Group name (optional)"), text: $name)
      TextEditor(text: $input).font(.system(.body, design: .monospaced)).frame(height: 106)
        .border(.quaternary).focused($editing).onAppear { editing = true }
      Text(
        L(
          mode.isSubscription(input)
            ? "Happ compatibility uses a random device ID per provider. It may count as a new device."
            : "Paste a subscription, server links, Base64 or JSON.")
      )
      .font(.caption).foregroundStyle(.secondary)
      HStack {
        Button(L("Choose file…")) {
          let panel = NSOpenPanel()
          if panel.runModal() == .OK, let url = panel.url {
            do { input = try String(contentsOf: url, encoding: .utf8) } catch {
              model.warning = "Choose a UTF-8 text or JSON file."
            }
          }
        }
        Spacer()
        if model.importing { ProgressView().controlSize(.small) }
        Button(L("Cancel")) {
          model.warning = nil
          model.adding = false
        }.keyboardShortcut(.cancelAction)
        Button(L("Import")) {
          model.warning = nil
          model.add(input, name: name, mode: mode)
        }.keyboardShortcut(.defaultAction).disabled(input.isEmpty)
      }
    }.disabled(model.importing).interactiveDismissDisabled(model.importing).padding(24).frame(
      width: 390
    )
    .alert(
      L("Add Subscription"),
      isPresented: Binding(
        get: { model.warning != nil },
        set: { if !$0 { model.warning = nil } })
    ) {
      Button(L("OK")) { model.warning = nil }
    } message: {
      Text(L(model.warning ?? ""))
    }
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
          Label(L(rules.mode.title), systemImage: "network")
        }.fixedSize().disabled(!model.canChangeRouting)
        if rules.mode != .tunnel {
          Text(L("Local port")).foregroundStyle(.secondary)
          TextField(L("Local port"), value: $rules.port, format: .number.grouping(.never))
            .labelsHidden().frame(width: 75).disabled(!model.editable)
        }
        Spacer()
        if rules.locked {
          Label(L("Kill switch"), systemImage: "lock.fill").foregroundStyle(.secondary)
        } else {
          Picker(L("Routing policy"), selection: $rules.policy) {
            Text(L("Bypass")).tag(Policy.bypass)
            Text(L("Proxy selected")).tag(Policy.only)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 234).disabled(!model.editable)
        }
      }.padding(.horizontal, 18)
      HStack(spacing: 18) {
        sectionButton(L("Apps"), rules.apps.count, 0)
        sectionButton(L("Domains"), rules.terms.count, 1)
        Spacer()
      }.padding(.horizontal, 20)
        .overlay(alignment: .bottom) { Divider() }
      if rules.locked {
        VStack(spacing: 10) {
          Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(.tint)
          Text(L("Exceptions suspended")).font(.headline)
          Text(L("Your saved rules resume when the kill switch is off.")).foregroundStyle(
            .secondary
          )
          .multilineTextAlignment(.center)
        }.padding().frame(maxHeight: .infinity)
      } else if section == 0 {
        appList
      } else {
        domains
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
      }.frame(height: 32).foregroundStyle(section == index ? Theme.lemon : Color.secondary)
        .overlay(alignment: .bottom) {
          if section == index { Capsule().fill(Theme.lemon).frame(height: 2) }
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
          ? (rules.apps.isEmpty
            ? "Turning on an app selects TUN mode."
            : "App rules are paused. Switch to TUN to use them.")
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
