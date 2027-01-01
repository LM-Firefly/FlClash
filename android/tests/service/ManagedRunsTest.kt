package com.follow.clash.service

import com.follow.clash.common.AccessControlMode
import com.follow.clash.common.RunId
import com.follow.clash.service.models.AccessControlProps
import com.follow.clash.service.models.TunnelNetwork
import com.follow.clash.service.models.VpnOptions
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

private val options = VpnOptions(
    enable = true,
    accessControlProps = AccessControlProps(
        enable = false,
        mode = AccessControlMode.ACCEPT_SELECTED,
        acceptList = emptyList(),
        rejectList = emptyList(),
    ),
    allowBypass = false,
    bypassDomain = emptyList(),
    tunnel = TunnelNetwork(
        refused = null,
        address = null,
        addresses = emptyList(),
        dns = emptyList(),
        routes = emptyList(),
        mtu = 1500,
        hijackedDns = emptyList(),
        congestionController = null,
    ),
)

private class Resources : RunResources {
    val events = mutableListOf<String>()
    var failAttach = false
    var letsGo = true
    var duringOpen: () -> Unit = {}

    override fun startModules() {
        events += "modules up"
    }

    override fun stopModules() {
        events += "modules down"
    }

    override fun openTunnel(options: VpnOptions): Tunnel {
        duringOpen()
        return object : Tunnel {
            override fun attach() {
                events += "attach"
                check(!failAttach) { "the core is not running" }
            }

            override fun discard() {
                events += "discard"
            }

            override fun detach(): Boolean {
                events += "detach"
                return letsGo
            }
        }
    }
}

class ManagedRunsTest {
    private val resources = Resources()
    private val runs = ManagedRuns(resources)

    private fun start(serial: Long, paused: Boolean = false, admitted: () -> Boolean = { true }) =
        runs.start(RunId(1, serial), options, paused, admitted)

    @Test
    fun `a Core that fails to take the tunnel still has it detached`() {
        resources.failAttach = true

        val error = runCatching { start(1) }.exceptionOrNull()

        assertTrue(error is IllegalStateException)
        assertEquals(listOf("modules up", "attach", "modules down", "detach"), resources.events)
        assertNull(runs.end())
    }

    @Test
    fun `an end releases that run once and names it`() {
        start(1)

        assertEquals(RunId(1, 1), runs.end())
        assertNull(runs.end())
        assertEquals(listOf("modules up", "attach", "modules down", "detach"), resources.events)
    }

    @Test
    fun `a new run takes over the modules and has the tunnel of the previous one detached`() {
        start(1)
        start(2)

        assertEquals(
            listOf("modules up", "attach", "detach", "attach"),
            resources.events,
        )
        assertEquals(RunId(1, 2), runs.end())
    }

    @Test
    fun `a pause gives up the tunnel and keeps the modules for when it goes on`() {
        start(1)
        start(2, paused = true)
        assertEquals(listOf("modules up", "attach", "detach"), resources.events)

        start(3)
        assertEquals(listOf("modules up", "attach", "detach", "attach"), resources.events)
        assertEquals(RunId(1, 3), runs.end())
    }

    @Test
    fun `a tunnel the Core keeps fails the stop and is there for the next`() {
        start(1)
        resources.letsGo = false
        assertThrows(IllegalStateException::class.java) { runs.stop() }
        assertThrows("nothing takes its place", IllegalStateException::class.java) { start(2) }
        resources.events.clear()

        resources.letsGo = true
        runs.stop()
        assertEquals(listOf("detach"), resources.events)
        assertNull(runs.end())
    }

    @Test
    fun `a run no longer wanted discards its tunnel and never attaches it`() {
        val error = runCatching { start(1) { false } }.exceptionOrNull()

        assertTrue(error is IllegalStateException)
        assertEquals(listOf("modules up", "discard", "modules down"), resources.events)
    }

    @Test
    fun `a run ended while its tunnel opens discards it whatever the caller wants`() {
        resources.duringOpen = { runs.end() }

        val error = runCatching { start(1) }.exceptionOrNull()

        assertTrue(error is IllegalStateException)
        assertEquals(listOf("modules up", "modules down", "discard"), resources.events)
    }
}
