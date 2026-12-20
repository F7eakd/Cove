import SwiftUI

enum ServerColor {
  static func protocolTint(_ kind: String) -> Color {
    switch kind.lowercased() {
    case "vless": return .blue
    case "vmess": return .indigo
    case "trojan": return .purple
    case "shadowsocks", "shadowsocksr", "ss": return .teal
    case "hy2", "hysteria2", "hysteria": return .orange
    case "tuic": return .pink
    case "wireguard", "wg": return .green
    case "http", "https", "socks", "socks5": return .cyan
    default: return .mint
    }
  }
  static func latency(_ result: ServerResult) -> Color {
    if result.pingFailed { return .red }
    guard let ms = result.latency else { return .teal }
    return ms < 100 ? .green : ms < 250 ? .orange : .red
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
        if section.group == nil { Image(systemName: "star.fill").foregroundStyle(.yellow) }
        Text(section.title).fontWeight(.semibold).lineLimit(1)
        Text(String(count)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
          .padding(.horizontal, 6).padding(.vertical, 1).background(.quaternary, in: Capsule())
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
        .foregroundStyle(starred ? Color.yellow : Color.secondary)
        .frame(width: 24, height: 26).contentShape(Rectangle())
    }.buttonStyle(.plain).help(label).accessibilityLabel(label)
  }
}
