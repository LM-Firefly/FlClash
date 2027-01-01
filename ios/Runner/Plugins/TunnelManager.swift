import NetworkExtension
import UIKit

/// The system's VPN configuration of this app, and what it and the extension say of the tunnel.
@MainActor
final class TunnelManager {
  struct Snapshot {
    let vpn: String
    let record: String?
    let held: Bool
    let network: NetworkWatch.Below?
  }

  var onSnapshot: ((Snapshot) -> Void)?

  private let directory: URL?
  private var manager: NETunnelProviderManager?
  private var observers: [NSObjectProtocol] = []
  private let network = NetworkWatch()
  /// What the configuration was last given, in this process.
  private var followed: OnDemand?
  private var edits: Task<Void, Error>?

  init(directory: URL?) {
    self.directory = directory
  }

  func watch() async {
    for name in [Notification.Name.NEVPNStatusDidChange, .NEVPNConfigurationChange] {
      observers.append(
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
          [weak self] _ in
          Task { @MainActor in
            if name == .NEVPNConfigurationChange {
              await self?.load()
            } else if self?.manager == nil {
              // Not read yet, which would be told as disconnected.
              return
            }
            self?.report()
          }
        })
    }
    observers.append(
      NotificationCenter.default.addObserver(
        forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
      ) { [weak self] _ in
        Task { @MainActor in self?.network.refresh() }
      })
    network.onChange = { [weak self] in self?.report() }
    watchRecord()
    await load()
    network.turn(on: onDemand()?.rules.isEmpty == false)
    report()
  }

  func unwatch() {
    observers.forEach(NotificationCenter.default.removeObserver)
    observers = []
    let center = CFNotificationCenterGetDarwinNotifyCenter()
    CFNotificationCenterRemoveEveryObserver(center, Unmanaged.passUnretained(self).toOpaque())
    network.turn(on: false)
  }

  private func watchRecord() {
    CFNotificationCenterAddObserver(
      CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
      { _, observer, _, _, _ in
        guard let observer else {
          return
        }
        let manager = Unmanaged<TunnelManager>.fromOpaque(observer).takeUnretainedValue()
        Task { @MainActor in
          if manager.manager != nil {
            manager.report()
          }
        }
      }, TunnelGroup.recordChanged?.rawValue, nil, .deliverImmediately)
  }

  /// Returns once the system took the request, which on the first start asks for the user's consent.
  func start(_ request: String) async throws {
    try await edit { [self] in
      let manager = try await ruled()
      try manager.start(request: request)
    }
    report()
  }

  func hold() async throws {
    try await edit { [self] in
      _ = try await ruled()
    }
    report()
  }

  func stop() async throws {
    defer { report() }
    try await edit { [self] in try await manager?.turnOff() }
  }

  func standingChanged() async throws {
    let next = onDemand()
    network.turn(on: next?.rules.isEmpty == false)
    try await edit { [self] in
      if manager == nil {
        await load()
      }
      guard let manager, let next, next != followed else {
        return
      }
      // The first of a process says what already holds, which starts and stops nothing.
      if followed == nil {
        let rules = next.system
        manager.onDemandRules = rules
        manager.isOnDemandEnabled = manager.isOnDemandEnabled && !rules.isEmpty
        try await manager.save()
      } else {
        try await manager.follow(next)
      }
      followed = next
    }
    report()
    try await send(.standingChanged)
  }

  func send(_ message: TunnelMessage) async throws {
    guard let session = manager?.connection as? NETunnelProviderSession,
      session.status == .connected || session.status == .reasserting
    else {
      return
    }
    try await withCheckedThrowingContinuation { (sent: CheckedContinuation<Void, Error>) in
      do {
        try session.sendProviderMessage(Data(message.rawValue.utf8)) { @Sendable _ in sent.resume() }
      } catch {
        sent.resume(throwing: error)
      }
    }
  }

  /// The system's state is read first: the extension writes its record before it lets that change.
  private func report() {
    let vpn: String
    switch manager?.connection.status {
    case .connecting: vpn = "connecting"
    case .connected, .reasserting: vpn = "connected"
    case .disconnecting: vpn = "disconnecting"
    default: vpn = "disconnected"
    }
    let record = directory.flatMap {
      try? String(contentsOf: TunnelGroup.record(in: $0), encoding: .utf8)
    }
    onSnapshot?(
      Snapshot(
        vpn: vpn, record: record, held: manager?.isHeld ?? false, network: network.below))
    TunnelControl.reload()
  }

  private func load() async {
    manager = try? await NETunnelProviderManager.loadAllFromPreferences().first
  }

  private func edit(_ work: @escaping @MainActor () async throws -> Void) async throws {
    let edit = Task { [edits] in
      _ = await edits?.result
      try await work()
    }
    edits = edit
    try await edit.value
  }

  private func onDemand() -> OnDemand? {
    directory.flatMap(OnDemand.read)
  }

  private func ruled() async throws -> NETunnelProviderManager {
    let manager = try await NETunnelProviderManager.loadAllFromPreferences().first
      ?? NETunnelProviderManager()
    if manager.protocolConfiguration == nil || !manager.isEnabled {
      let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
      let tunnel = NETunnelProviderProtocol()
      tunnel.providerBundleIdentifier = "\(Bundle.main.bundleIdentifier ?? "").PacketTunnel"
      tunnel.serverAddress = name
      manager.protocolConfiguration = tunnel
      manager.localizedDescription = name
    }
    let next = onDemand()
    try await manager.enable(next?.system)
    followed = next
    self.manager = manager
    return manager
  }
}
