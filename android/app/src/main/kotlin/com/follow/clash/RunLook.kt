package com.follow.clash

import com.follow.clash.models.HostNetwork
import com.follow.clash.models.HostRun
import com.follow.clash.models.SharedState
import com.follow.clash.service.models.PauseNotice

internal enum class TileLook { RUNNING, PAUSED, STOPPED }

internal val HostRun.tileLook
    get() = when {
        isPaused -> TileLook.PAUSED
        ready -> TileLook.RUNNING
        else -> TileLook.STOPPED
    }

private fun SharedState.nameOf(network: HostNetwork): String? = when (network.kind) {
    "wifi" -> network.ssid ?: "Wi-Fi"
    "cellular" -> cellularNetwork
    "ethernet" -> wiredNetwork
    else -> null
}

internal fun SharedState.pauseNotice(run: HostRun): PauseNotice? {
    if (!run.isPaused) return null
    val name = run.network?.let(::nameOf)
    return PauseNotice(
        title = name?.let { pausedOn.replace("{network}", it) } ?: suspended,
        text = resumesOnLeave,
        resumeText = keepRunning.takeIf { run.canResume },
    )
}
