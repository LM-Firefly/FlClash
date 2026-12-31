package com.follow.clash.models

import com.follow.clash.storedStateFrom
import com.google.gson.Gson
import com.google.gson.JsonParser
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

/** `SharedState` is written by the host, in `services/host/src/engine/service_look.rs`. */
class SharedStateTest {
    private val gson = Gson()
    private val kept = File("../../services/host/tests/wire/service_look.json").readText()
    private val former = File("../../test/fixtures/shared_state_before_replay.json").readText()

    @Test
    fun `the constructed default keeps every fallback`() {
        val defaults = SharedState()

        assertEquals("FlClash", defaults.currentProfileName)
        assertEquals("Stop", defaults.stopText)
        assertEquals(false, defaults.onlyStatisticsProxy)
        assertEquals(true, defaults.showStopAction)
    }

    @Test
    fun `an empty document still yields the declared defaults`() {
        // Every SharedState parameter has a default, so Kotlin emits a no-arg constructor
        // that Gson uses instead of its Unsafe fallback. Losing a default on any one
        // parameter would silently turn the absent fields below into nulls.
        val state = gson.fromJson("{}", SharedState::class.java)

        assertNotNull(state)
        assertEquals("Starting VPN...", state.startTip)
        assertEquals("FlClash", state.currentProfileName)
    }

    @Test
    fun `a snapshot that still carries the switch reads as one without it`() {
        val state = gson.fromJson("""{"currentProfileName":"Work","trafficStatistics":false}""", SharedState::class.java)

        assertEquals(SharedState(currentProfileName = "Work"), state)
    }

    @Test
    fun `a partial document keeps defaults for the fields it omits`() {
        val state = gson.fromJson("""{"currentProfileName":"Work"}""", SharedState::class.java)

        assertEquals("Work", state.currentProfileName)
        assertEquals("Stop", state.stopText)
        assertEquals("Stopping VPN...", state.stopTip)
    }

    @Test
    fun `a null json document decodes to null so the caller can fall back`() {
        assertNull(gson.fromJson("null", SharedState::class.java))
        assertNull(gson.fromJson(null as String?, SharedState::class.java))
    }

    @Test
    fun `the first start after an upgrade is given the setup the old app left`() {
        val stored = storedStateFrom(null, former)

        val legacy = requireNotNull(stored.legacySetup)
        assertEquals(setOf("selection", "options", "tailscaleInbound"), legacy.keySet())
        assertEquals("HK", legacy.getAsJsonObject("selection").get("Proxy").asString)
        assertEquals("Work", stored.shared.currentProfileName)
        assertEquals(legacy, storedStateFrom(kept, former).legacySetup)
        assertNull(storedStateFrom(null, "{}").legacySetup)
    }

    @Test
    fun `every field is the one the host writes`() {
        val state = gson.fromJson(kept, SharedState::class.java)

        assertEquals(JsonParser.parseString(kept), gson.toJsonTree(state))
    }

    @Test
    fun `what the host kept goes before what an app from before left`() {
        assertEquals("Arrêter", storedStateFrom(kept, former).shared.stopText)
        assertEquals("Work", storedStateFrom("{", former).shared.currentProfileName)
        assertEquals(StoredState(), storedStateFrom("{", "["))
        assertEquals(SharedState(), storedStateFrom(null, null).shared)
    }
}
