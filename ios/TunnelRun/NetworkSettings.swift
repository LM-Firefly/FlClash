import NetworkExtension

/// Of the network the app saved, what the system's settings are made of.
struct TunnelNetwork: Decodable, Equatable {
  struct HTTPProxy: Decodable, Equatable {
    let bypass: [String]
  }

  let addresses: [String]
  let dns: [String]
  let routes: [String]
  let mtu: Int
  let httpProxy: HTTPProxy?
}

struct RunError: LocalizedError, Equatable {
  let code: String
  let message: String

  var errorDescription: String? { message }
}

extension TunnelNetwork {
  /// `proxyPort` is where the Core listens; 0 leaves the system without a proxy.
  func settings(proxyPort: Int) throws -> NEPacketTunnelNetworkSettings {
    let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
    let addresses = try addresses.map(Prefix.init)
    let routes = try routes.map(Prefix.init)
    settings.mtu = mtu as NSNumber

    let v4 = addresses.filter { !$0.isIPv6 }
    if !v4.isEmpty {
      let ipv4 = NEIPv4Settings(addresses: v4.map(\.address), subnetMasks: v4.map(\.mask))
      ipv4.includedRoutes = routes.filter { !$0.isIPv6 }.map {
        NEIPv4Route(destinationAddress: $0.address, subnetMask: $0.mask)
      }
      settings.ipv4Settings = ipv4
    }
    let v6 = addresses.filter(\.isIPv6)
    if !v6.isEmpty {
      let ipv6 = NEIPv6Settings(
        addresses: v6.map(\.address), networkPrefixLengths: v6.map { $0.length as NSNumber })
      ipv6.includedRoutes = routes.filter(\.isIPv6).map {
        NEIPv6Route(destinationAddress: $0.address, networkPrefixLength: $0.length as NSNumber)
      }
      settings.ipv6Settings = ipv6
    }

    let dns = NEDNSSettings(servers: self.dns)
    // The empty domain sends every name here, not only those of a search domain.
    dns.matchDomains = [""]
    settings.dnsSettings = dns
    if let httpProxy, proxyPort > 0 {
      settings.proxySettings = httpProxy.settings(port: proxyPort)
    }
    return settings
  }
}

extension TunnelNetwork.HTTPProxy {
  fileprivate func settings(port: Int) -> NEProxySettings {
    let settings = NEProxySettings()
    let server = NEProxyServer(address: "127.0.0.1", port: port)
    settings.httpServer = server
    settings.httpEnabled = true
    settings.httpsServer = server
    settings.httpsEnabled = true
    settings.exceptionList = bypass
    settings.matchDomains = [""]
    return settings
  }
}

private struct Prefix {
  let address: String
  let length: Int
  let isIPv6: Bool

  init(_ text: String) throws {
    let parts = text.split(separator: "/")
    guard parts.count == 2, let length = Int(parts[1]) else {
      throw RunError(code: "input", message: "Not a network: \(text)")
    }
    address = String(parts[0])
    isIPv6 = address.contains(":")
    self.length = length
    guard (0...(isIPv6 ? 128 : 32)).contains(length) else {
      throw RunError(code: "input", message: "Not a network: \(text)")
    }
  }

  var mask: String {
    let bits = length == 0 ? 0 : UInt32.max << (32 - UInt32(length))
    return [24, 16, 8, 0].map { String(bits >> $0 & 0xff) }.joined(separator: ".")
  }
}
