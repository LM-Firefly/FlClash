package com.follow.clash

import com.follow.clash.models.HostNetwork
import com.follow.clash.models.HostRun
import com.follow.clash.models.SharedState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class RunLookTest {
    private val state = SharedState()

    private fun paused(network: HostNetwork?) = HostRun(running = true, suspended = true, network = network)

    @Test
    fun `the tile tells a paused run from one that runs and one that does not`() {
        assertEquals(TileLook.STOPPED, HostRun(suspended = true).tileLook)
        assertEquals(TileLook.PAUSED, paused(null).tileLook)
        assertEquals(TileLook.PAUSED, paused(null).copy(ready = true).tileLook)
        assertEquals(TileLook.RUNNING, HostRun(running = true, ready = true).tileLook)
    }

    @Test
    fun `the notification names the network the run is paused in`() {
        assertNull(state.pauseNotice(HostRun(running = true, ready = true)))
        assertEquals("Paused on Home", state.pauseNotice(paused(HostNetwork("wifi", "Home")))?.title)
        assertEquals("Paused", state.pauseNotice(paused(null))?.title)
    }

    @Test
    fun `it offers to keep running where the host takes that`() {
        val run = paused(HostNetwork("wifi", "Home"))
        assertNull(state.pauseNotice(run)?.resumeText)
        assertNotNull(state.pauseNotice(run.copy(canResume = true))?.resumeText)
    }
}
