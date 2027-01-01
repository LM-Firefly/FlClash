import Network
import NetworkExtension
import os

private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "FlClash", category: "tunnel")

/// The system's side of the run, which `tunnel` decides.
final class PacketTunnelProvider: NEPacketTunnelProvider, @unchecked Sendable {
  @MainActor private var isStartAccepted = false
  /// From the system's stop or the `leave` of the run on, the interface is left as it is.
  @MainActor private var isStopped = false
  @MainActor private var onStarted: ((Error?) -> Void)?
  @MainActor private var onStopped: (() -> Void)?
  @MainActor private var usageRequests: [(@Sendable (Data?) -> Void)?] = []
  /// Answered by the run, after a second at most, or as the tunnel ends.
  @MainActor private var sleepRequests: [@Sendable () -> Void] = []
  @MainActor private let paths = NWPathMonitor()
  @MainActor private let pressure = DispatchSource.makeMemoryPressureSource(
    eventMask: .all, queue: .main)

  override func startTunnel(
    options: [String: NSObject]?, completionHandler: @escaping @Sendable (Error?) -> Void
  ) {
    let request = options?[TunnelGroup.requestKey] as? String
    DispatchQueue.main.async { [self] in
      guard let shared = TunnelGroup.directory else {
        completionHandler(RunError(code: "input", message: "The app group is not available"))
        return
      }
      // Once the tunnel is up the system resolver is the tunnel's own.
      var input: [String: Any] = [
        "shared": shared.path, "network": ["dns": SystemResolver.servers()],
      ]
      input["request"] = request
      onStarted = completionHandler
      isStartAccepted = Tunnel.start(input, for: self)
      guard isStartAccepted else {
        onStarted = nil
        completionHandler(RunError(code: "internal", message: "The tunnel did not start"))
        return
      }
      watchPressure()
    }
  }

  override func stopTunnel(
    with reason: NEProviderStopReason, completionHandler: @escaping @Sendable () -> Void
  ) {
    DispatchQueue.main.async { [self] in
      guard isStartAccepted else {
        completionHandler()
        return
      }
      isStopped = true
      onStopped = completionHandler
      Tunnel.tell("stop", ["reason": reason.rawValue])
    }
  }

  override func sleep(completionHandler: @escaping @Sendable () -> Void) {
    let deadline = DispatchTime.now() + 1
    DispatchQueue.main.async { [self] in
      guard isStartAccepted, !isStopped else {
        completionHandler()
        return
      }
      sleepRequests.append(completionHandler)
      Tunnel.tell("sleep")
      DispatchQueue.main.asyncAfter(deadline: deadline) { self.answerSleep() }
    }
  }

  override func handleAppMessage(
    _ messageData: Data, completionHandler: (@Sendable (Data?) -> Void)?
  ) {
    let message = String(data: messageData, encoding: .utf8).flatMap(TunnelMessage.init)
    DispatchQueue.main.async { [self] in
      guard isStartAccepted, let message else {
        completionHandler?(nil)
        return
      }
      if message == .takeUsage {
        usageRequests.append(completionHandler)
      }
      Tunnel.tell(message.rawValue)
      if message != .takeUsage {
        completionHandler?(nil)
      }
    }
  }

  @MainActor
  func handle(_ ask: TunnelAskMessage) {
    switch ask.ask {
    case "establish": setUp(ask) { ["fd": TunnelDescriptor.copy() ?? -1] }
    case "reproxy": setUp(ask) { [:] }
    case "readNetwork": Tunnel.answer(ask.id, ok: ["dns": SystemResolver.servers()])
    case "up": started()
    case "changed":
      if let name = TunnelGroup.recordChanged {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, name, nil, nil, true)
      }
    case "usageKept":
      if !usageRequests.isEmpty {
        usageRequests.removeFirst()?(nil)
      }
    case "slept": answerSleep()
    case "leave": leave(ask.code.map { RunError(code: $0, message: ask.message ?? "") })
    case "log": log.error("\(ask.message ?? "", privacy: .public)")
    default: break
    }
  }

  @MainActor
  private func setUp(
    _ ask: TunnelAskMessage, then given: @escaping @MainActor () -> [String: Any]
  ) {
    guard let network = ask.network else {
      return
    }
    Task { @MainActor in
      guard !isStopped else {
        return
      }
      do {
        try await setTunnelNetworkSettings(network.settings(proxyPort: ask.port ?? 0))
        if !isStopped {
          Tunnel.answer(ask.id, ok: given())
        }
      } catch {
        Tunnel.answer(ask.id, failed: error)
      }
    }
  }

  @MainActor
  private func started() {
    onStarted?(nil)
    onStarted = nil
    TunnelControl.reload()
    paths.pathUpdateHandler = { path in
      let index = path.status == .satisfied ? path.availableInterfaces.first?.index : nil
      let network: Any = index.map { ["id": $0] as Any } ?? NSNull()
      Tunnel.tell("networkChanged", ["network": network])
    }
    paths.start(queue: .main)
  }

  @MainActor
  private func answerSleep() {
    let requests = sleepRequests
    sleepRequests = []
    for answer in requests {
      answer()
    }
  }

  /// Answers what the system still waits for, then ends the process.
  @MainActor
  private func leave(_ error: RunError?) {
    isStopped = true
    answerSleep()
    if let onStarted {
      onStarted(error)
    } else if onStopped == nil {
      cancelTunnelWithError(error)
    }
    Task {
      await TunnelControl.reloadBeforeExit()
      quit()
    }
    Task {
      try? await Task.sleep(nanoseconds: 500_000_000)
      quit()
    }
  }

  @MainActor
  private func quit() {
    onStopped?()
    exit(0)
  }

  @MainActor
  private func watchPressure() {
    pressure.setEventHandler { [pressure] in
      let level = pressure.data.contains(.critical) ? 2 : pressure.data.contains(.warning) ? 1 : 0
      Tunnel.tell("pressure", ["level": level])
    }
    pressure.activate()
  }
}
