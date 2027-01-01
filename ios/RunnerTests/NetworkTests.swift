import NetworkExtension
import Testing

@MainActor
struct NetworkSettingsTests {
  private func network(
    addresses: [String] = ["172.19.0.1/30", "fdfe::1/126"],
    routes: [String] = ["0.0.0.0/0", "10.0.0.0/9", "::/0"], bypass: [String]? = nil
  ) -> TunnelNetwork {
    TunnelNetwork(
      addresses: addresses, dns: ["172.19.0.2", "fdfe::2"], routes: routes, mtu: 4064,
      httpProxy: bypass.map(TunnelNetwork.HTTPProxy.init))
  }

  @Test func everyPartOfTheNetworkIsSet() throws {
    let settings = try network(bypass: ["localhost"]).settings(proxyPort: 7890)

    #expect(settings.mtu == 4064)
    #expect(settings.ipv4Settings?.addresses == ["172.19.0.1"])
    #expect(settings.ipv4Settings?.subnetMasks == ["255.255.255.252"])
    let v4 = settings.ipv4Settings?.includedRoutes?.map {
      "\($0.destinationAddress) \($0.destinationSubnetMask)"
    }
    #expect(v4 == ["0.0.0.0 0.0.0.0", "10.0.0.0 255.128.0.0"])
    #expect(settings.ipv6Settings?.addresses == ["fdfe::1"])
    #expect(settings.ipv6Settings?.networkPrefixLengths == [126])
    #expect(settings.ipv6Settings?.includedRoutes?.map(\.destinationAddress) == ["::"])
    #expect(settings.dnsSettings?.servers == ["172.19.0.2", "fdfe::2"])
    #expect(settings.dnsSettings?.matchDomains == [""])
    #expect(settings.proxySettings?.httpEnabled == true)
    #expect(settings.proxySettings?.httpsServer?.address == "127.0.0.1")
    #expect(settings.proxySettings?.httpsServer?.port == 7890)
    #expect(settings.proxySettings?.exceptionList == ["localhost"])
  }

  @Test func aFamilyWithoutAnAddressIsLeftOut() throws {
    let settings = try network(addresses: ["172.19.0.1/30"]).settings(proxyPort: 0)

    #expect(settings.ipv6Settings == nil)
  }

  @Test func thereIsNoProxyWithoutTheOptionOrAPort() throws {
    #expect(try network(bypass: []).settings(proxyPort: 0).proxySettings == nil)
    #expect(try network().settings(proxyPort: 7890).proxySettings == nil)
  }

  @Test(arguments: ["10.0.0.1", "10.0.0.1/33", "fdfe::1/129", "10.0.0.1/x", ""])
  func whatIsNoNetworkIsRefused(text: String) {
    #expect(throws: RunError.self) { try network(addresses: [text]).settings(proxyPort: 0) }
  }
}

struct SystemResolverTests {
  @Test func theSystemsResolversAreSocketAddresses() {
    for server in SystemResolver.servers() {
      #expect(server.hasSuffix(":53"))
    }
  }

  @Test func aLinkLocalResolverHasItsInterfaceByNumber() {
    var server = res_9_sockaddr_union()
    server.sin6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
    server.sin6.sin6_family = sa_family_t(AF_INET6)
    server.sin6.sin6_port = in_port_t(53).bigEndian
    server.sin6.sin6_scope_id = if_nametoindex("lo0")
    inet_pton(AF_INET6, "fe80::1", &server.sin6.sin6_addr)
    #expect(SystemResolver.text(server) == "[fe80::1%\(if_nametoindex("lo0"))]:53")
  }
}
