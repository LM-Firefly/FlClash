import NetworkExtension

struct OnDemandRule: Decodable, Equatable, Sendable {
  let kind: String?
  let ssid: String?
  let action: String

  /// None for a kind of network a phone's system does not know.
  var system: NEOnDemandRule? {
    let rule: NEOnDemandRule =
      action == "pause" ? NEOnDemandRuleDisconnect() : NEOnDemandRuleConnect()
    switch kind {
    case nil: rule.interfaceTypeMatch = .any
    case "wifi": rule.interfaceTypeMatch = .wiFi
    case "cellular": rule.interfaceTypeMatch = .cellular
    default: return nil
    }
    rule.ssidMatch = ssid.map { [$0] }
    return rule
  }
}

struct OnDemand: Equatable, Sendable {
  var rules: [OnDemandRule] = []
  /// Whether the host says they pause the run in this network.
  var paused = false

  var system: [NEOnDemandRule] { rules.compactMap(\.system) }

  private struct Standing: Decodable {
    struct Rules: Decodable {
      let rules: [OnDemandRule]?
    }

    let onDemand: Rules?
    let paused: Bool?
  }

  static func read(in directory: URL) -> OnDemand? {
    let file = directory.appendingPathComponent("tunnel/standing.json")
    guard let data = try? Data(contentsOf: file),
      let standing = try? JSONDecoder().decode(Standing.self, from: data)
    else {
      return nil
    }
    return OnDemand(rules: standing.onDemand?.rules ?? [], paused: standing.paused ?? false)
  }
}
