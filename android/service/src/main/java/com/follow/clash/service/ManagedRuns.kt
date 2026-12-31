package com.follow.clash.service

import com.follow.clash.common.RunId
import com.follow.clash.service.models.VpnOptions
import java.util.concurrent.atomic.AtomicReference

interface RunResources {
    fun startModules()

    fun stopModules()

    /** Null for a service that has none. */
    fun openTunnel(options: VpnOptions): Tunnel?
}

interface Tunnel {
    fun attach()

    fun discard()

    fun detach(): Boolean
}

/** [end] invalidates the run at once, never waiting for a start in flight, and releases only what it took. */
class ManagedRuns(private val resources: RunResources) {
    private class Run(val id: RunId) {
        var modules = false
        var tunnel: Tunnel? = null
    }

    private val lock = Any()
    private val current = AtomicReference<Run?>()
    private var opened: Run? = null

    fun start(id: RunId, options: VpnOptions, paused: Boolean, admitted: () -> Boolean) {
        val run = Run(id)
        try {
            synchronized(lock) {
                val last = opened
                current.set(run)
                check(last == null || detach(last)) { STILL_UP }
                opened = run
                if (last?.modules == true) last.modules = false else resources.startModules()
                run.modules = true
            }
            if (paused) return
            val tunnel = resources.openTunnel(options) ?: return
            synchronized(lock) {
                // Taken before the Core has it: a Core that fails to take the descriptor still
                // leaves the system routing into it, so the failure has to release it too.
                if (current.get() !== run || !admitted()) {
                    tunnel.discard()
                    error("The run ended before its tunnel was handed over")
                }
                run.tunnel = tunnel
                tunnel.attach()
            }
        } catch (error: Exception) {
            current.compareAndSet(run, null)
            synchronized(lock) { release(run) }
            throw error
        }
    }

    fun end(): RunId? {
        val run = current.getAndSet(null) ?: return null
        synchronized(lock) { release(run) }
        return run.id
    }

    /** An [end] that fails while the Core has the tunnel still. The next one tries again. */
    fun stop() {
        val run = current.getAndSet(null) ?: return
        check(synchronized(lock) { release(run) }) { STILL_UP }
    }

    private fun release(run: Run): Boolean {
        try {
            if (run.modules) {
                run.modules = false
                resources.stopModules()
            }
        } finally {
            if (detach(run) && opened === run) opened = null
            opened?.takeIf { it.tunnel != null }?.let { current.compareAndSet(null, it) }
        }
        return run.tunnel == null
    }

    private fun detach(run: Run): Boolean {
        if (run.tunnel?.detach() != false) run.tunnel = null
        return run.tunnel == null
    }

    private companion object {
        const val STILL_UP = "The Core still has the tunnel"
    }
}
