import Darwin

enum TunnelDescriptor {
  // <sys/sys_domain.h> and <net/if_utun.h>, which the iOS SDK leaves out.
  private static let systemControl: Int32 = 2
  private static let interfaceName: Int32 = 2

  static func copy() -> Int32? {
    guard let descriptor = (0...1024).first(where: isTunnel) else {
      return nil
    }
    let copy = dup(descriptor)
    return copy < 0 ? nil : copy
  }

  private static func isTunnel(_ descriptor: Int32) -> Bool {
    withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(IFNAMSIZ)) { name in
      var length = socklen_t(name.count)
      return getsockopt(descriptor, systemControl, interfaceName, name.baseAddress, &length) == 0
        && String(cString: name.baseAddress!).hasPrefix("utun")
    }
  }
}
