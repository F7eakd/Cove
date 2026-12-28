import SwiftUI

enum ServerColor {
  static let coral = Color(red: 1, green: 0.53, blue: 0.49)
  static func latency(_ result: ServerResult) -> Color {
    if result.pingFailed { return coral }
    guard let ms = result.latency else { return Theme.lemon }
    if ms < 100 { return Color(red: 0.52, green: 0.87, blue: 0.64) }
    return ms < 250 ? Theme.lemon : Color(red: 1, green: 0.71, blue: 0.46)
  }
}

extension ServerResult {
  var pingText: String {
    if pingFailed { return L("No reply") }
    return latency.map { ($0 == 0 ? "<1" : String($0)) + " " + L("ms") } ?? L("Ping")
  }
}

struct PingControl: View {
  @EnvironmentObject var model: Session
  @Environment(\.accessibilityReduceMotion) private var reduce
  let node: Server
  var body: some View {
    let result = model.results[node.id] ?? ServerResult()
    let pending = model.probing.contains(node.id)
    let color = pending ? Theme.lemon : ServerColor.latency(result)
    Button {
      Task { await model.probe(node) }
    } label: {
      HStack(spacing: 4) {
        if pending {
          ProgressView().controlSize(.mini)
        } else if result.pingFailed || result.latency == nil {
          Image(systemName: result.pingFailed ? "arrow.clockwise" : "waveform.path.ecg")
        } else {
          Circle().fill(color).frame(width: 5, height: 5)
        }
        Text(pending ? "…" : result.pingText).contentTransition(.numericText())
      }.font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(color)
        .padding(.horizontal, 9).frame(height: 25).background(color.opacity(0.10), in: Capsule())
        .contentShape(Capsule())
    }.buttonStyle(.plain).fixedSize().disabled(!model.canProbe(node))
      .help(
        L(
          result.pingFailed
            ? "Retry ping to enable server tools." : "Time an HTTPS request through this profile.")
      )
      .accessibilityLabel(L(result.pingFailed ? "Retry ping" : "Ping") + " · " + node.title)
      .accessibilityValue(pending ? L("Updating…") : result.pingText)
      .animation(reduce ? nil : .smooth(duration: 0.22), value: pending)
  }
}

struct SectionTitle: View {
  @EnvironmentObject var model: Session
  @Environment(\.accessibilityReduceMotion) var reduce
  let section: ServerSection
  let searching: Bool
  let count: Int
  var body: some View {
    let folded = !searching && model.library.collapsedSections?.contains(section.id) == true
    Button {
      withAnimation(reduce ? nil : .easeInOut(duration: 0.16)) { model.fold(section) }
    } label: {
      HStack(spacing: 6) {
        if !searching {
          Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(
            .secondary
          )
          .rotationEffect(.degrees(folded ? 0 : 90)).frame(width: 12)
        }
        if section.group == nil { Image(systemName: "star.fill").foregroundStyle(Theme.lemon) }
        Text(section.title).font(.headline).lineLimit(1)
        Text(String(count)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
          .padding(.horizontal, 6).padding(.vertical, 1).background(
            .white.opacity(0.075), in: Capsule())
        Spacer(minLength: 0)
      }.frame(minHeight: 22).contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(searching)
      .help(searching ? section.title : L(folded ? "Expand" : "Collapse") + " · " + section.title)
      .accessibilityValue(L(folded ? "Expand" : "Collapse"))
  }
}

struct StarButton: View {
  @EnvironmentObject var model: Session
  let node: Server
  var body: some View {
    let starred = model.library.favoriteIDs?.contains(node.id) == true
    let label = L(starred ? "Remove from Favorites" : "Add to Favorites")
    Button {
      model.star(node)
    } label: {
      Image(systemName: starred ? "star.fill" : "star")
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(starred ? Theme.lemon : Color.white.opacity(0.48))
        .frame(width: 24, height: 26).contentShape(Rectangle())
    }.buttonStyle(.plain).help(label).accessibilityLabel(label)
  }
}
