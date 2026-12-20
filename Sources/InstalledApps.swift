import Foundation

struct InstalledApp: Identifiable, Sendable {
  let path: String
  let name: String
  var id: String { path }

  static func scan(extra: [String]) -> [InstalledApp] {
    let fm = FileManager.default
    let home = fm.homeDirectoryForCurrentUser
    let roots = [
      URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications"),
      URL(fileURLWithPath: "/System/Applications"),
    ]
    var paths = Set(extra)
    for root in roots {
      guard
        let files = fm.enumerator(
          at: root, includingPropertiesForKeys: [.isPackageKey],
          options: [.skipsPackageDescendants, .skipsHiddenFiles], errorHandler: { _, _ in true })
      else { continue }
      for case let file as URL in files {
        if file.pathExtension.lowercased() == "app" {
          files.skipDescendants()
          paths.insert(file.path)
        }
      }
    }
    var seen = Set<String>()
    return paths.sorted().compactMap { path -> InstalledApp? in
      let url = URL(fileURLWithPath: path)
      let canonical = url.resolvingSymlinksInPath().path
      guard !path.hasSuffix("/Cove.app"), seen.insert(canonical).inserted else { return nil }
      let name = fm.displayName(atPath: path)
      return InstalledApp(
        path: path, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name)
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
}

extension Rules {
  mutating func setApp(_ path: String, enabled: Bool) {
    if enabled {
      guard !apps.contains(path) else { return }
      apps.append(path)
      mode = .tunnel
    } else {
      apps.removeAll { $0 == path }
    }
  }
}
