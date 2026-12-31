import Darwin
import Foundation

enum SystemResolver {
  /// Once the tunnel is up these can be the tunnel's own.
  static func servers() -> [String] {
    var state: __res_9_state = .init()
    guard res_9_ninit(&state) == 0 else {
      return []
    }
    defer { res_9_ndestroy(&state) }
    var addresses = [res_9_sockaddr_union](
      repeating: res_9_sockaddr_union(), count: Int(MAXNS))
    let count = res_9_getservers(&state, &addresses, MAXNS)
    return addresses.prefix(Int(count)).compactMap(text)
  }

  static func text(_ server: res_9_sockaddr_union) -> String? {
    var server = server
    let port = UInt16(bigEndian: server.sin.sin_port)
    let numeric = withUnsafePointer(to: &server) { union in
      union.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
        withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(NI_MAXHOST)) { host in
          getnameinfo(
            address, socklen_t(address.pointee.sa_len), host.baseAddress, socklen_t(host.count),
            nil, 0, NI_NUMERICHOST) == 0 ? String(cString: host.baseAddress!) : nil
        }
      }
    }
    guard let host = numeric else {
      return nil
    }
    guard host.contains(":") else {
      return "\(host):\(port)"
    }
    // The Core reads a zone only by the interface's number.
    let scope = server.sin6.sin6_scope_id
    let zone = scope == 0 ? "" : "%\(scope)"
    return "[\(host.prefix { $0 != "%" })\(zone)]:\(port)"
  }
}
