import Foundation

enum TunnelGroup {
  static let requestKey = "request"
  private static let identifierKey = "APP_GROUP_IDENTIFIER"

  /// Read from the app by its extensions too, so that all have the same one after the app is signed again.
  private static let identifier: String? = {
    guard let built = Bundle.main.object(forInfoDictionaryKey: identifierKey) as? String else {
      return nil
    }
    let signed = program(of: Bundle.main.bundleURL).map(SignedGroups.read) ?? []
    return choose(from: signed, built: built)
  }()

  static func choose(from signed: [String], built: String) -> String {
    signed.first { $0 == built } ?? signed.first { $0.hasPrefix(built) } ?? signed.first ?? built
  }

  static func program(of bundle: URL) -> URL? {
    let isExtension = bundle.pathExtension == "appex"
    let app =
      isExtension ? bundle.deletingLastPathComponent().deletingLastPathComponent() : bundle
    return Bundle(url: app)?.executableURL
  }

  static var directory: URL? {
    identifier.flatMap {
      FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
    }
  }

  /// Posted by the extension once its record says something else.
  static var recordChanged: CFNotificationName? {
    identifier.map { CFNotificationName("\($0).tunnel.record" as CFString) }
  }

  static func record(in directory: URL) -> URL {
    directory.appendingPathComponent("tunnel/run.json")
  }

  /// The starts left for the system to make.
  static func removeStarts(in directory: URL) {
    let files = FileManager.default
    let tunnel = directory.appendingPathComponent("tunnel")
    for name in (try? files.contentsOfDirectory(atPath: tunnel.path)) ?? []
    where name.hasPrefix("start-") {
      try? files.removeItem(at: tunnel.appendingPathComponent(name))
    }
  }
}

/// The app's only messages to the extension. Neither carries a value.
enum TunnelMessage: String {
  case takeUsage
  case standingChanged
}
