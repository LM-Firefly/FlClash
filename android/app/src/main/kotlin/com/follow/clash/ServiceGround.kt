package com.follow.clash

import com.follow.clash.common.RunId
import com.follow.clash.models.Asked
import com.follow.clash.service.ManagedService
import com.follow.clash.system.PermissionAnswer
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext
import kotlin.random.Random

internal interface ServiceSystem {
    /** Asks the user for what a start needs. Null where nobody can be asked. */
    suspend fun askToStart(): PermissionAnswer?

    suspend fun mayOpenVpn(quiet: Boolean): Boolean

    /** [onLost] may come on any thread once it is bound. */
    fun binding(vpn: Boolean, onLost: (String) -> Unit): ServiceBinding

    fun stopServices()
}

internal interface ServiceBinding {
    val connected: ManagedService?

    suspend fun bind(): ManagedService

    fun unbind()
}

internal class ServiceGround(
    private val system: ServiceSystem,
    private val tell: (session: Int, params: Map<String, Any?>) -> Unit,
    private val log: (String) -> Unit,
) {
    private class Bound(val session: Int, val run: RunId, val vpn: Boolean, val binding: ServiceBinding) {
        @Volatile
        var isUp = false
    }

    // A broadcast the last process queued names none of this one's runs.
    private val generation = Random.nextLong()

    @Volatile
    private var bound: Bound? = null

    private var session = 0

    private var isAsked = false

    suspend fun follow(requests: Flow<Pair<Int, Asked?>>) = requests.collectLatest { (session, asked) ->
        if (session != this.session) {
            this.session = session
            // What the host that is gone asked for goes with it.
            if (isAsked) {
                isAsked = false
                runCatching { takeDown() }.onFailure { log("Unable to stop background service: $it") }
            }
        }
        if (asked != null) answer(session, asked)
    }

    fun revoked(run: RunId): Boolean {
        val taken = bound?.takeIf { it.run == run } ?: return false
        lost(taken)
        return true
    }

    private fun lost(gone: Bound) = tell(gone.session, mapOf("tell" to "lost", "id" to gone.run.serial))

    private suspend fun answer(session: Int, asked: Asked) {
        isAsked = true
        val came: Pair<String, Any> = try {
            "ok" to when (asked.ask) {
                "permission" -> mapOf("notifications" to system.askToStart()?.name)
                "consent" -> mapOf("vpn" to system.mayOpenVpn(asked.quiet))
                "establish" -> emptyMap<String, Any>().also { setUp(session, asked) }
                "leave" -> emptyMap<String, Any>().also {
                    takeDown()
                    isAsked = false
                }
                else -> error("Unknown step: ${asked.ask}")
            }
        } catch (error: Exception) {
            currentCoroutineContext().ensureActive()
            val isStop = asked.ask == "leave"
            log("Unable to ${if (isStop) "stop" else "start"} background service: $error")
            "failed" to when {
                isStop -> mapOf("code" to "service_stop", "message" to STOP_FAILED_MESSAGE)
                else -> mapOf("code" to "service", "message" to START_FAILED_MESSAGE)
            }
        }
        tell(session, mapOf("tell" to "answer", "id" to asked.id, came))
    }

    private suspend fun setUp(session: Int, asked: Asked) {
        val options = requireNotNull(asked.options)
        val last = bound?.takeIf { it.isUp && it.vpn == options.enable }
        val service = last?.binding?.connected
        if (service == null && bound != null) takeDown()
        val run = RunId(generation, asked.id)
        val binding = last?.binding?.takeIf { service != null } ?: bindingOf(options.enable)
        val next = Bound(session, run, options.enable, binding).also { bound = it }
        val context = currentCoroutineContext()
        (service ?: binding.bind()).start(run, options, asked.paused) { context.isActive }
        next.isUp = true
        checkNotNull(binding.connected) { "The service was lost while it started" }
    }

    private fun bindingOf(vpn: Boolean): ServiceBinding {
        lateinit var binding: ServiceBinding
        binding = system.binding(vpn) { message ->
            log("Background service disconnected: $message")
            bound?.takeIf { it.isUp && it.binding === binding }?.let(::lost)
        }
        return binding
    }

    // One the system started itself, for an always-on VPN or after the process was
    // killed, outlives every binding this process holds.
    private suspend fun takeDown() = withContext(NonCancellable) {
        bound?.let {
            it.isUp = false
            it.binding.connected?.stop()
            bound = null
            it.binding.unbind()
        }
        system.stopServices()
    }

    private companion object {
        const val START_FAILED_MESSAGE = "Failed to start service."
        const val STOP_FAILED_MESSAGE = "The VPN is still running."
    }
}
