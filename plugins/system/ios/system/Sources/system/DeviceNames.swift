import UIKit

@MainActor
final class DeviceNames: @preconcurrency IosDeviceApi {
  func names() throws -> [String] {
    [UIDevice.current.name, UIDevice.current.model]
  }
}
