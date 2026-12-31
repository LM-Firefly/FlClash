import NetworkExtension
import Testing

@MainActor
struct TunnelSwitchTests {
  private final class FakeConfiguration: TunnelConfiguration {
    var isEnabled = true
    var isOnDemandEnabled = false
    var onDemandRules: [NEOnDemandRule]?
    var status = NEVPNStatus.disconnected
    var saveError: Error?
    private(set) var calls: [String] = []

    func save() async throws {
      calls.append("save \(isEnabled) \(isOnDemandEnabled)")
      if let saveError { throw saveError }
    }

    func removeStarts() { calls.append("remove starts") }

    func start(request: String?) throws { calls.append("start") }

    func stop() { calls.append("stop") }
  }

  private let configuration = FakeConfiguration()
  private let home = OnDemandRule(kind: "wifi", ssid: "home", action: "pause")
  private let rest = OnDemandRule(kind: nil, ssid: nil, action: "run")

  private var ruled: OnDemand { OnDemand(rules: [home, rest]) }

  @Test func withoutAConfigurationNothingFails() async throws {
    let tunnel = TunnelSwitch(nil)

    try await tunnel.turn(on: true)

    #expect(tunnel.state == .notSetUp)
  }

  @Test func aConfigurationAnotherVpnReplacedIsEnabledBeforeTheStart() async throws {
    configuration.isEnabled = false

    try await TunnelSwitch(configuration).turn(on: true)

    #expect(configuration.calls == ["save true false", "start"])
  }

  @Test func turningOffOnlyStops() async throws {
    configuration.isEnabled = false

    try await TunnelSwitch(configuration).turn(on: false)

    #expect(configuration.calls == ["remove starts", "stop"])
  }

  @Test func turningOnKeepsItOnDemandWhereThereAreRules() async throws {
    configuration.onDemandRules = ruled.system

    try await TunnelSwitch(configuration).turn(on: true)

    #expect(configuration.calls == ["save true true", "start"])
  }

  @Test func onDemandIsOffBeforeTheStopAndStaysOffAfterFailures() async throws {
    configuration.onDemandRules = ruled.system
    configuration.isOnDemandEnabled = true
    let tunnel = TunnelSwitch(configuration)

    #expect(tunnel.state == .paused)
    try await tunnel.turn(on: false)

    #expect(configuration.calls == ["save true false", "remove starts", "stop"])
    #expect(tunnel.state == .off)
  }

  @Test func aStopThatCannotBeSavedIsAnErrorAndStopsNothing() async throws {
    configuration.isOnDemandEnabled = true
    configuration.saveError = CancellationError()
    let tunnel = TunnelSwitch(configuration)

    await #expect(throws: CancellationError.self) { try await tunnel.turn(on: false) }

    #expect(configuration.calls == ["save true false"])
    #expect(tunnel.state == .paused)
  }

  @Test func theStartsLeftAreRemovedAndNothingElse() throws {
    let files = FileManager.default
    let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let tunnel = directory.appendingPathComponent("tunnel")
    try files.createDirectory(at: tunnel, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: directory) }
    for name in ["start-1.json", "standing.json"] {
      try Data().write(to: tunnel.appendingPathComponent(name))
    }

    TunnelGroup.removeStarts(in: directory)

    #expect(try files.contentsOfDirectory(atPath: tunnel.path) == ["standing.json"])
  }

  @Test func aRunThatIsNowPausedIsStoppedAndLeftToTheSystem() async throws {
    configuration.status = .connected

    try await configuration.follow(OnDemand(rules: [home, rest], paused: true))

    #expect(configuration.calls == ["save true true", "stop"])
  }

  @Test func aHeldRunThatIsNoLongerPausedIsStarted() async throws {
    configuration.isOnDemandEnabled = true

    try await configuration.follow(OnDemand(rules: [home, rest], paused: true))
    try await configuration.follow(ruled)

    #expect(configuration.calls == ["save true true", "save true true", "start"])
  }

  @Test func aHeldRunStartsWhenOnDemandIsTurnedOff() async throws {
    configuration.isOnDemandEnabled = true

    try await configuration.follow(OnDemand())

    #expect(configuration.calls == ["save true false", "start"])
  }

  @Test func newRulesStartNothingThatWasOff() async throws {
    try await configuration.follow(ruled)

    #expect(configuration.calls == ["save true false"])
  }
}
