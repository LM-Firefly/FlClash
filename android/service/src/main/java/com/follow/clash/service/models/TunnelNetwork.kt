package com.follow.clash.service.models

import java.net.InetAddress

/** Where the host names a reason in [refused], the lists are absent, and null for all their type says. */
data class TunnelNetwork(
    val refused: String?,
    val address: String?,
    val addresses: List<String>,
    val dns: List<String>,
    val routes: List<String>,
    val mtu: Int,
    val hijackedDns: List<String>,
    val congestionController: String?,
)

private fun isIpv6(text: String) = ':' in text

private fun TunnelNetwork.withoutIpv6() = copy(
    addresses = addresses.filterNot(::isIpv6),
    dns = dns.filterNot(::isIpv6),
    routes = routes.filterNot(::isIpv6),
    hijackedDns = hijackedDns.filterNot(::isIpv6),
)

/** Returns what of it the system took. */
internal fun TunnelNetwork.install(
    addAddress: (InetAddress, Int) -> Unit,
    addRoute: (InetAddress, Int) -> Unit,
    addDns: (String) -> Unit,
    onIpv6Failure: (Exception) -> Unit,
): TunnelNetwork {
    require(refused == null) { "The VPN cannot have the $refused \"${address.orEmpty()}\"" }
    val (v6, v4) = addresses.partition(::isIpv6)
    v4.forEach { it.addWith(addAddress) }
    val taken = try {
        v6.forEach { it.addWith(addAddress) }
        this
    } catch (error: Exception) {
        onIpv6Failure(error)
        withoutIpv6()
    }
    for ((ipv6, routes) in taken.routes.groupBy(::isIpv6)) {
        try {
            routes.forEach { it.addWith(addRoute) }
        } catch (_: Exception) {
            addRoute(InetAddress.getByName(if (ipv6) "::" else "0.0.0.0"), 0)
        }
    }
    taken.dns.forEach(addDns)
    return taken
}

private fun String.addWith(add: (InetAddress, Int) -> Unit) {
    val (address, prefix) = split('/')
    add(InetAddress.getByName(address), prefix.toInt())
}
