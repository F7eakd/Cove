import Foundation

struct FailoverPolicy {
  // A single missed check is never an outage. Keep an incident open across
  // automatic reconnects until an HTTPS request actually succeeds.
  var failed = Set<String>()
  var attempts = 0
  var incident = false
  mutating func recordFailure(_ id: String) -> Bool {
    let first = !incident
    incident = true
    failed.insert(id)
    return first
  }
  mutating func recover() { self = Self() }

  func candidates(_ nodes: [Server], active: String, locked: Bool, times: [String: Int]) -> [Server]
  {
    var seen = failed
    seen.insert(active)
    return nodes.enumerated().compactMap { index, node -> (Int, Int, Server)? in
      let id = node.id
      guard seen.insert(id).inserted, !locked || (try? Endpoint(node)) != nil else { return nil }
      return (times[id] ?? Int.max, index, node)
    }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map { $0.2 }
  }

  // Test at most three independent backends at a time. Stop starting new
  // workers after the deadline and drain in-flight workers before reconnecting.
  static func rank(_ nodes: [Server], measure: @escaping @Sendable (Server) -> Int?) async -> [(
    Server, Int
  )] {
    let deadline = ContinuousClock.now.advanced(by: .seconds(20))
    return await withTaskGroup(of: (Int, Int?).self) { group in
      var next = 0
      var hits = [(Int, Int)]()
      while next < min(nodes.count, 3) {
        let i = next
        next += 1
        group.addTask { (i, Task.isCancelled ? nil : measure(nodes[i])) }
      }
      while let (i, value) = await group.next() {
        if let value, value >= 0 { hits.append((i, value)) }
        if !Task.isCancelled, next < nodes.count, ContinuousClock.now < deadline {
          let j = next
          next += 1
          group.addTask { (j, Task.isCancelled ? nil : measure(nodes[j])) }
        }
      }
      if Task.isCancelled { return [] }
      return hits.sorted { ($0.1, $0.0) < ($1.1, $1.0) }.map { (nodes[$0.0], $0.1) }
    }
  }
}
