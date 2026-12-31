import Flutter
import NetworkExtension

/// The native half of `IosTunnelPlatform`.
@MainActor
final class TunnelPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let manager = TunnelManager(directory: TunnelGroup.directory)

  static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = TunnelPlugin()
    let messenger = registrar.messenger()
    registrar.addMethodCallDelegate(
      plugin, channel: FlutterMethodChannel(name: channelName("tunnel"), binaryMessenger: messenger)
    )
    FlutterEventChannel(name: channelName("tunnel/snapshots"), binaryMessenger: messenger)
      .setStreamHandler(plugin)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "sharedDirectory":
      result(TunnelGroup.directory?.path)
    case "start":
      answer(result) { [manager] in try await manager.start(call.arguments as? String ?? "") }
    case "hold":
      answer(result) { [manager] in try await manager.hold() }
    case "stop":
      answer(result) { [manager] in try await manager.stop() }
    case "takeUsage":
      answer(result) { [manager] in try await manager.send(.takeUsage) }
    case "standingChanged":
      answer(result) { [manager] in try await manager.standingChanged() }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    manager.onSnapshot = {
      events([
        "vpn": $0.vpn, "record": $0.record, "held": $0.held ? "true" : nil,
        "network": $0.network?.kind, "ssid": $0.network?.ssid,
      ])
    }
    Task { await manager.watch() }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    manager.unwatch()
    manager.onSnapshot = nil
    return nil
  }

  private func answer(_ result: @escaping FlutterResult, _ work: @escaping () async throws -> Void)
  {
    Task {
      do {
        try await work()
        result(nil)
      } catch {
        result(
          FlutterError(
            code: Self.isRefusal(error) ? "permission" : "system",
            message: error.localizedDescription, details: nil))
      }
    }
  }

  /// What saving the configuration ends in when the user does not allow it.
  private static func isRefusal(_ error: Error) -> Bool {
    (error as? NEVPNError)?.code == .configurationReadWriteFailed
  }
}

/// The app's Dart code names its channels after the package, whatever the bundle is called.
func channelName(_ name: String) -> String {
  "com.follow.clash/\(name)"
}
