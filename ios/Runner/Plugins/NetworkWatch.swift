import Network
import NetworkExtension

/// The network below any VPN. Watched only while there are rules, as it reads the Wi-Fi's name.
@MainActor
final class NetworkWatch {
  struct Below: Equatable {
    let kind: String
    let ssid: String?
  }

  var onChange: (() -> Void)?

  private(set) var below: Below?
  private var monitor: NWPathMonitor?
  private var reading: Task<Void, Never>?

  func turn(on: Bool) {
    guard on != (monitor != nil) else {
      return
    }
    guard on else {
      monitor?.cancel()
      reading?.cancel()
      (monitor, reading, below) = (nil, nil, nil)
      return
    }
    // A VPN is of the type `other`.
    let monitor = NWPathMonitor(prohibitedInterfaceTypes: [.other])
    monitor.pathUpdateHandler = { [weak self] path in
      let kind = Self.kind(of: path)
      DispatchQueue.main.async { self?.read(kind) }
    }
    monitor.start(queue: .main)
    self.monitor = monitor
  }

  /// Another Wi-Fi joined while the app was suspended can leave the path as it was.
  func refresh() {
    if let monitor {
      read(Self.kind(of: monitor.currentPath))
    }
  }

  private func read(_ kind: String?) {
    reading?.cancel()
    reading = Task {
      let ssid = kind == "wifi" ? await NEHotspotNetwork.fetchCurrent()?.ssid : nil
      guard !Task.isCancelled else {
        return
      }
      below = kind.map { Below(kind: $0, ssid: ssid) }
      onChange?()
    }
  }

  private nonisolated static func kind(of path: Network.NWPath) -> String? {
    guard path.status == .satisfied else {
      return nil
    }
    if path.usesInterfaceType(.wifi) {
      return "wifi"
    }
    if path.usesInterfaceType(.cellular) {
      return "cellular"
    }
    return path.usesInterfaceType(.wiredEthernet) ? "ethernet" : "other"
  }
}
