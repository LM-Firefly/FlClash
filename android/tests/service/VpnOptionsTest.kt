package com.follow.clash.service.models

import com.google.gson.Gson
import com.google.gson.JsonParser
import java.io.File
import java.net.InetAddress
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class VpnOptionsTest {
    private val sent = File("../../test/fixtures/vpn_options.json").readText()
    private val options = Gson().fromJson(sent, VpnOptions::class.java)
    private val addresses = mutableListOf<String>()
    private val routes = mutableListOf<String>()
    private val dns = mutableListOf<String>()
    private var failure: Exception? = null

    private fun VpnOptions.install(
        takes: (String) -> Boolean = { true },
    ): TunnelNetwork {
        fun add(to: MutableList<String>) = { ip: InetAddress, prefix: Int ->
            val text = "${ip.hostAddress}/$prefix"
            require(takes(text)) { text }
            to.add(text)
            Unit
        }
        return tunnel.install(add(addresses), add(routes), { dns.add(it) }, { failure = it })
    }

    @Test
    fun `installs exactly what the host sends`() {
        assertEquals(options.tunnel, options.install())
        assertEquals(listOf("10.1.2.1/24", "fd12:0:0:0:0:0:0:1/64"), addresses)
        assertEquals(
            listOf("10.1.2.0/31", "10.1.2.2/32", "2000:0:0:0:0:0:0:0/3", "fd12:0:0:0:0:0:0:2/128"),
            routes,
        )
        assertEquals(listOf("10.1.2.2", "fd12::2"), dns)
        assertEquals(listOf("0.0.0.0"), options.tunnel.hijackedDns)
        assertEquals(1400, options.tunnel.mtu)
        assertEquals("bbr", options.tunnel.congestionController)
    }

    @Test
    fun `no routes are none and not all`() {
        options.copy(tunnel = options.tunnel.copy(routes = emptyList())).install()
        assertTrue(routes.isEmpty())
    }

    @Test
    fun `a route the system rejects sends the rest of its family through`() {
        options.install { it != "10.1.2.0/31" }
        assertEquals(listOf("0.0.0.0/0", "2000:0:0:0:0:0:0:0/3", "fd12:0:0:0:0:0:0:2/128"), routes)
    }

    @Test
    fun `the route to the DNS server is no exception`() {
        options.install { it != "fd12:0:0:0:0:0:0:2/128" }
        assertEquals(listOf("10.1.2.0/31", "10.1.2.2/32", "2000:0:0:0:0:0:0:0/3", "0:0:0:0:0:0:0:0/0"), routes)
    }

    @Test
    fun `a family whose every route is rejected fails the start`() {
        assertThrows(IllegalArgumentException::class.java) {
            options.install { it != "10.1.2.0/31" && it != "0.0.0.0/0" }
        }
    }

    @Test
    fun `an IPv6 address the system rejects leaves IPv4 alone`() {
        val taken = options.copy(tunnel = options.tunnel.copy(hijackedDns = options.tunnel.dns))
            .install { ':' !in it }
        assertEquals("fd12:0:0:0:0:0:0:1/64", failure?.message)
        assertEquals(listOf("10.1.2.0/31", "10.1.2.2/32"), routes)
        assertEquals(listOf("10.1.2.2"), dns)
        assertEquals(dns, taken.hijackedDns)
        assertEquals(listOf("10.1.2.1/24"), taken.addresses)
    }

    @Test
    fun `an address the host refuses fails the start and is named`() {
        val json = JsonParser.parseString(sent).asJsonObject
        json.add("tunnel", JsonParser.parseString("""{"refused":"address","address":"10.0.0.1/24 "}"""))
        val refused = Gson().fromJson(json, VpnOptions::class.java)
        val error = assertThrows(IllegalArgumentException::class.java) { refused.install() }
        assertTrue(error.message, "\"10.0.0.1/24 \"" in error.message!!)
        assertTrue(addresses.isEmpty())
    }

    @Test
    fun `a tunnel without its routes is no tunnel`() {
        val json = JsonParser.parseString(sent).asJsonObject
        json["tunnel"].asJsonObject.remove("routes")
        val cut = Gson().fromJson(json, VpnOptions::class.java)
        assertThrows(NullPointerException::class.java) { cut.install() }
    }
}
