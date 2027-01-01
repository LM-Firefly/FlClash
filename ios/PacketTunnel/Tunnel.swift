import Foundation

/// As `services/tunnel/src/platform.rs` writes it.
struct TunnelAskMessage: Decodable, Sendable {
  let ask: String
  let id: Int?
  let network: TunnelNetwork?
  let port: Int?
  let code: String?
  let message: String?
}

enum Tunnel {
  static func start(_ input: [String: Any], for provider: PacketTunnelProvider) -> Bool {
    guard let input = text(input) else {
      return false
    }
    return tunnel_start(input, ask, Unmanaged.passRetained(provider).toOpaque())
  }

  static func tell(_ name: String, _ values: [String: Any] = [:]) {
    if let message = text(values.merging(["tell": name]) { _, name in name }) {
      tunnel_tell(message)
    }
  }

  static func answer(_ id: Int?, ok: [String: Any]) {
    tell("answer", ["id": id ?? 0, "ok": ok])
  }

  static func answer(_ id: Int?, failed error: Error) {
    let error =
      error as? RunError ?? RunError(code: "internal", message: error.localizedDescription)
    tell("answer", ["id": id ?? 0, "failed": ["code": error.code, "message": error.message]])
  }

  private static func text(_ value: [String: Any]) -> String? {
    (try? JSONSerialization.data(withJSONObject: value)).map { String(decoding: $0, as: UTF8.self) }
  }
}

// Outside any type: Swift ends the process when a closure of the main actor runs on another thread.
private func ask(_ context: UnsafeMutableRawPointer?, _ text: UnsafePointer<CChar>) -> Bool {
  let provider = Unmanaged<PacketTunnelProvider>.fromOpaque(context!).takeUnretainedValue()
  let data = Data(String(cString: text).utf8)
  guard let message = try? JSONDecoder().decode(TunnelAskMessage.self, from: data) else {
    return false
  }
  DispatchQueue.main.async { provider.handle(message) }
  return true
}
