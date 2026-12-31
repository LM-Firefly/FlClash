import WidgetKit

enum TunnelControl {
  static let kind = "tunnel"

  static func reload() {
    if #available(iOS 18.0, *) {
      ControlCenter.shared.reloadControls(ofKind: kind)
    }
  }

  /// A request is lost with the process that sent it, until the system answers one sent after it.
  static func reloadBeforeExit() async {
    if #available(iOS 18.0, *) {
      reload()
      _ = try? await ControlCenter.shared.currentControls()
    }
  }
}
