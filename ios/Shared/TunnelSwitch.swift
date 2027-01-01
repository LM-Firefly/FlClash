@preconcurrency import NetworkExtension

@MainActor
protocol TunnelConfiguration: AnyObject {
  var isEnabled: Bool { get set }
  var isOnDemandEnabled: Bool { get set }
  var onDemandRules: [NEOnDemandRule]? { get set }
  var status: NEVPNStatus { get }
  func save() async throws
  func start(request: String?) throws
  func stop()
  func removeStarts()
}

extension TunnelConfiguration {
  var isUp: Bool {
    [.connecting, .connected, .reasserting].contains(status)
  }

  var isHeld: Bool { isEnabled && isOnDemandEnabled && !isUp }

  private var isRuled: Bool { onDemandRules?.isEmpty == false }

  func enable(_ rules: [NEOnDemandRule]? = nil) async throws {
    let isNewlyRuled = rules.map { !$0.isEmpty || isRuled } ?? false
    if isNewlyRuled {
      onDemandRules = rules
    }
    if isNewlyRuled || !isEnabled || isOnDemandEnabled != isRuled {
      isEnabled = true
      isOnDemandEnabled = isRuled
      try await save()
    }
  }

  /// On demand goes first, or the system starts the tunnel again.
  func turnOff() async throws {
    if isOnDemandEnabled {
      isOnDemandEnabled = false
      do {
        try await save()
      } catch {
        isOnDemandEnabled = true
        throw error
      }
    }
    removeStarts()
    stop()
  }

  func follow(_ next: OnDemand) async throws {
    let isRunning = isUp || isHeld
    let rules = next.system
    onDemandRules = rules
    isOnDemandEnabled = isRunning && !rules.isEmpty
    try await save()
    guard isRunning else {
      return
    }
    if next.paused, isUp {
      stop()
    } else if !next.paused, !isUp {
      try start(request: nil)
    }
  }
}

extension NETunnelProviderManager: TunnelConfiguration {
  var status: NEVPNStatus { connection.status }

  func save() async throws {
    try await saveToPreferences()
    // A configuration just saved cannot be started until it is read back.
    try await loadFromPreferences()
  }

  func start(request: String?) throws {
    try connection.startVPNTunnel(
      options: request.map { [TunnelGroup.requestKey: $0 as NSString] })
  }

  func stop() {
    connection.stopVPNTunnel()
  }

  func removeStarts() {
    TunnelGroup.directory.map(TunnelGroup.removeStarts)
  }
}

/// Leaves creating the configuration to the app, as that asks for the user's consent.
@MainActor
struct TunnelSwitch {
  enum State {
    case notSetUp, off, paused, on
  }

  private let configuration: TunnelConfiguration?

  init(_ configuration: TunnelConfiguration?) {
    self.configuration = configuration
  }

  static func load() async -> TunnelSwitch {
    do {
      return TunnelSwitch(try await NETunnelProviderManager.loadAllFromPreferences().first)
    } catch {
      NSLog("Reading the VPN configuration: %@", error.localizedDescription)
      return TunnelSwitch(nil)
    }
  }

  var state: State {
    guard let configuration else {
      return .notSetUp
    }
    return configuration.isUp ? .on : configuration.isHeld ? .paused : .off
  }

  func turn(on: Bool) async throws {
    guard let configuration else {
      return
    }
    guard on else {
      try await configuration.turnOff()
      return
    }
    // The user may have chosen another VPN since.
    try await configuration.enable()
    try configuration.start(request: nil)
  }
}
