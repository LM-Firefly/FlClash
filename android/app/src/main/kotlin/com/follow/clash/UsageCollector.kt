package com.follow.clash

import com.follow.clash.common.GlobalState
import com.follow.clash.core.Core
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.plus
import java.io.File

/** Drives [spool] from the published run state; switches reach it as commands on the service channel. */
internal class UsageCollector(
    private val spool: UsageSpool,
    private val runState: StateFlow<RunState>,
    private val log: (String) -> Unit,
) {
    fun start(scope: CoroutineScope) {
        scope.launch {
            var ran = false
            runState.map { it == RunState.STARTED }.distinctUntilChanged().collectLatest { running ->
                if (running) {
                    ran = true
                    while (true) {
                        step(UsageSpool::collect)
                        delay(PERIOD_MILLIS)
                    }
                } else if (ran) {
                    step(UsageSpool::endRun)
                }
            }
        }
    }

    private fun step(work: UsageSpool.() -> Unit) {
        runCatching { spool.work() }.onFailure { log("Unable to collect usage: $it") }
    }

    companion object {
        private const val PERIOD_MILLIS = 60_000L

        val spool: UsageSpool by lazy {
            UsageSpool(
                dir = File(GlobalState.application.noBackupFilesDir, "usage-spool"),
                source = object : UsageSource {
                    override fun take() = Core.takeUsage()

                    override fun ack(id: Long) = Core.ackUsage(id)

                    override fun stop() = Core.stopUsage()
                },
            )
        }

        fun launch() {
            spool.accept(GlobalState.application.usageRecording)
            UsageCollector(spool, ServiceState.runState, GlobalState::log).start(GlobalState + Dispatchers.IO)
        }
    }
}
