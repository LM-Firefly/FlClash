package com.follow.clash

import com.follow.clash.common.AccessControlMode
import com.follow.clash.common.RunId
import com.follow.clash.models.Asked
import com.follow.clash.service.ManagedService
import com.follow.clash.service.models.AccessControlProps
import com.follow.clash.service.models.TunnelNetwork
import com.follow.clash.service.models.VpnOptions
import com.follow.clash.system.PermissionAnswer
import com.google.gson.Gson
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

private class FakeSystem : ServiceSystem {
    val done = mutableListOf<String>()
    var notifications = CompletableDeferred(PermissionAnswer.GRANTED)
    var mayOpenVpn = CompletableDeferred(true)
    var bound = CompletableDeferred(Unit)
    var starting: () -> Unit = {}
    var stopping: () -> Unit = {}
    var lose: (String) -> Unit = {}
    var run: RunId? = null

    override suspend fun askToStart(): PermissionAnswer {
        done += "ask"
        return notifications.await()
    }

    override suspend fun mayOpenVpn(quiet: Boolean): Boolean {
        done += if (quiet) "look up consent" else "ask for consent"
        return mayOpenVpn.await()
    }

    override fun binding(vpn: Boolean, onLost: (String) -> Unit) = object : ServiceBinding {
        override var connected: ManagedService? = null

        override suspend fun bind(): ManagedService {
            bound.await()
            lose = { message ->
                connected = null
                onLost(message)
            }
            val service = object : ManagedService {
                override fun start(run: RunId, options: VpnOptions, paused: Boolean, admitted: () -> Boolean) {
                    this@FakeSystem.run = run
                    done += "start " + (if (vpn) "vpn" else "proxy") + (if (paused) " paused" else "")
                    starting()
                }

                override fun stop() {
                    done += "stop"
                    stopping()
                }
            }
            return service.also { connected = it }
        }

        override fun unbind() {
            done += "unbind"
        }
    }

    override fun stopServices() {
        done += "stop all"
    }
}

@OptIn(ExperimentalCoroutinesApi::class)
class ServiceGroundTest {
    private val system = FakeSystem()
    private val told = mutableListOf<String>()
    private var last: Map<String, Any?> = emptyMap()
    private val asked = MutableStateFlow<Pair<Int, Asked?>>(0 to null)
    private val ground = ServiceGround(
        system,
        tell = { session, params ->
            last = params
            val about = params["id"]
            val came = params["ok"] ?: params["failed"]?.let { "failed" }
            told += listOfNotNull("$session ${params["tell"]} $about", came?.toString()).joinToString(" ")
        },
        log = {},
    )
    private var step = 0L
    private var isFollowing = false

    private fun TestScope.hear(next: Pair<Int, Asked?>) {
        if (!isFollowing) {
            isFollowing = true
            backgroundScope.launch { ground.follow(asked) }
            testScheduler.runCurrent()
        }
        asked.value = next
        testScheduler.runCurrent()
    }

    private fun TestScope.ask(
        ask: String,
        vpn: Boolean = true,
        paused: Boolean = false,
        quiet: Boolean = false,
        session: Int = 0,
    ) {
        val options = options(vpn).takeIf { ask == "establish" }
        hear(session to Asked(++step, ask, quiet, paused, options))
    }

    private fun seen() = system.done.toList().also { system.done.clear() }

    private fun said() = told.toList().also { told.clear() }

    @Test
    fun `each step is done and told, and a leave takes down before it is answered`() = runTest {
        ask("permission")
        ask("consent")
        ask("establish")
        assertEquals(listOf("ask", "ask for consent", "start vpn"), seen())
        assertEquals(
            listOf("0 answer 1 {notifications=GRANTED}", "0 answer 2 {vpn=true}", "0 answer 3 {}"),
            said(),
        )

        ask("sleep")
        assertEquals("an unknown step takes nothing down", emptyList<String>(), seen())
        assertEquals(listOf("0 answer 4 failed"), said())

        ask("leave")
        assertEquals(listOf("stop", "unbind", "stop all"), seen())
        assertEquals(listOf("0 answer 5 {}"), said())
    }

    @Test
    fun `another kind of service takes the place of the last`() = runTest {
        ask("establish", vpn = false)
        ask("establish")
        assertEquals(listOf("start proxy", "stop", "unbind", "stop all", "start vpn"), seen())
    }

    @Test
    fun `a pause and what follows it keep the service that is there`() = runTest {
        ask("establish")
        ask("establish", paused = true)
        ask("establish")
        assertEquals(listOf("start vpn", "start vpn paused", "start vpn"), seen())
        ask("leave")
        assertEquals(listOf("stop", "unbind", "stop all"), seen())
    }

    @Test
    fun `a stop ends the wait for the user and for the service`() = runTest {
        system.mayOpenVpn = CompletableDeferred()
        ask("consent")
        ask("leave")
        assertEquals(listOf("ask for consent", "stop all"), seen())

        system.bound = CompletableDeferred()
        ask("establish")
        ask("leave")
        system.bound.complete(Unit)
        testScheduler.runCurrent()
        assertEquals(listOf("unbind", "stop all"), seen())
        assertEquals(listOf("0 answer 2 {}", "0 answer 4 {}"), said())
    }

    @Test
    fun `what the user answered is told as it is`() = runTest {
        system.notifications = CompletableDeferred(PermissionAnswer.ABANDONED)
        system.mayOpenVpn = CompletableDeferred(false)
        ask("permission")
        ask("consent", quiet = true)
        assertEquals(listOf("ask", "look up consent"), seen())
        assertEquals(listOf("0 answer 1 {notifications=ABANDONED}", "0 answer 2 {vpn=false}"), said())
    }

    @Test
    fun `a service that is lost as it starts fails the start, and later ends the run`() = runTest {
        system.starting = { system.lose("gone") }
        ask("establish")
        assertEquals(listOf("0 answer 1 failed"), said())

        system.starting = { error("refused") }
        ask("establish")
        assertEquals(listOf("0 answer 2 failed"), said())

        system.starting = {}
        ask("establish")
        system.lose("gone")
        assertEquals(listOf("0 answer 3 {}", "0 lost 3"), said())
    }

    @Test
    fun `only the run another app took the VPN from ends`() = runTest {
        ask("establish")
        val first = requireNotNull(system.run)
        ask("establish")
        said()
        assertFalse(ground.revoked(first))
        assertFalse("of an earlier process", ground.revoked(RunId(first.generation + 1, 2)))
        assertEquals(emptyList<String>(), said())
        assertTrue(ground.revoked(requireNotNull(system.run)))
        assertEquals(listOf("0 lost 2"), said())
    }

    @Test
    fun `a stop with nothing bound still ends one the system started`() = runTest {
        ask("leave")
        assertEquals(listOf("stop all"), seen())
        assertEquals(listOf("0 answer 1 {}"), said())
    }

    @Test
    fun `a service that did not stop is told as one, and is there to be stopped again`() = runTest {
        ask("establish")
        said()
        seen()
        system.stopping = { error("the Core does not answer") }
        ask("leave")
        assertEquals(listOf("stop"), seen())
        assertEquals(listOf("0 answer 2 failed"), said())

        system.stopping = {}
        ask("leave")
        assertEquals(listOf("stop", "unbind", "stop all"), seen())
        assertEquals(listOf("0 answer 3 {}"), said())
    }

    @Test
    fun `one that did not stop is stopped once the host is gone`() = runTest {
        ask("establish")
        system.stopping = { error("the Core does not answer") }
        ask("leave")
        seen()
        system.stopping = {}
        hear(1 to null)
        assertEquals(listOf("stop", "unbind", "stop all"), seen())
    }

    @Test
    fun `what a host that is gone asked for goes with it`() = runTest {
        hear(0 to null)
        assertEquals("nothing was asked, so what runs stays", emptyList<String>(), seen())
        ask("establish")
        seen()
        said()
        hear(1 to null)
        assertEquals(listOf("stop", "unbind", "stop all"), seen())
        assertEquals("the next host hears nothing of it", emptyList<String>(), said())

        ask("establish", session = 1)
        ask("leave", session = 1)
        seen()
        hear(2 to null)
        assertEquals(emptyList<String>(), seen())
    }

    @Test
    fun `the host and this name the steps the same`() = runTest {
        val sample = JsonParser.parseString(File("../../services/host/tests/wire/ground.json").readText()).asJsonObject
        fun saidLast(): JsonObject = Gson().toJsonTree(last).asJsonObject
        system.stopping = { error("the Core does not answer") }
        val steps = sample["steps"].asJsonArray.map { it.asJsonObject }
        val asked = steps.map { Gson().fromJson(it["asked"], Asked::class.java) }
        steps.zip(asked).forEach { (step, next) ->
            hear(0 to next.copy(options = next.options?.let { options(true) }))
            assertEquals(step["told"], saidLast())
        }
        assertTrue(ground.revoked(requireNotNull(system.run)))
        assertEquals(sample["lost"], saidLast())

        hear(0 to null)
        system.notifications = CompletableDeferred(PermissionAnswer.ABANDONED)
        hear(0 to asked.first())
        assertEquals(sample["abandoned"], saidLast())
    }

    private fun options(vpn: Boolean) = VpnOptions(
        enable = vpn,
        accessControlProps = AccessControlProps(false, AccessControlMode.ACCEPT_SELECTED, emptyList(), emptyList()),
        allowBypass = true,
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
}
