import Foundation
import NetworkExtension
import Testing

/// The cases the host is held to, so that the system judges as the app shows.
struct OnDemandTests {
  private struct Case: Decodable {
    struct Judged: Decodable {
      struct Network: Decodable {
        let kind: String
        let ssid: String?
      }

      let running: Bool
      let network: Network?
      let verdict: String
    }

    let name: String
    let rules: [OnDemandRule]?
    let judged: [Judged]
  }

  private static func cases() throws -> [Case] {
    let file = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().appendingPathComponent("../../test/fixtures/on_demand.json")
    return try JSONDecoder().decode([Case].self, from: Data(contentsOf: file))
  }

  /// As the system reads them: the first that matches the network decides.
  private func verdict(_ rules: [NEOnDemandRule], _ kind: NEOnDemandRuleInterfaceType, _ ssid: String?)
    -> String
  {
    let rule = rules.first { rule in
      (rule.interfaceTypeMatch == .any || rule.interfaceTypeMatch == kind)
        && rule.ssidMatch.map { ssid.map($0.contains) ?? false } ?? true
    }
    return rule?.action == .disconnect ? "pause" : "run"
  }

  @Test func theSystemsRulesJudgeAsTheHostDoes() throws {
    var judged = 0
    for example in try Self.cases() {
      let rules = OnDemand(rules: example.rules ?? []).system
      for case let expected in example.judged where expected.running {
        let kinds: [String: NEOnDemandRuleInterfaceType] = ["wifi": .wiFi, "cellular": .cellular]
        guard let network = expected.network, let kind = kinds[network.kind] else {
          continue
        }
        #expect(verdict(rules, kind, network.ssid) == expected.verdict, "\(example.name)")
        judged += 1
      }
    }
    #expect(judged > 5)
  }

  @Test func aKindAPhoneDoesNotKnowHasNoRule() {
    #expect(OnDemandRule(kind: "ethernet", ssid: nil, action: "pause").system == nil)
  }

  @Test func theStandingFileSaysTheRulesAndWhetherTheyPauseHere() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let tunnel = directory.appendingPathComponent("tunnel")
    try FileManager.default.createDirectory(at: tunnel, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    #expect(OnDemand.read(in: directory) == nil)

    let text = #"{"onDemand":{"rules":[{"kind":null,"ssid":null,"action":"pause"}],"mode":"rule"},"paused":true}"#
    try Data(text.utf8).write(to: tunnel.appendingPathComponent("standing.json"))

    let rule = OnDemandRule(kind: nil, ssid: nil, action: "pause")
    #expect(OnDemand.read(in: directory) == OnDemand(rules: [rule], paused: true))
  }
}
