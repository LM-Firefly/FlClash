package com.follow.clash.models

import com.follow.clash.service.models.VpnOptions
import com.google.gson.annotations.SerializedName

/** What the host's topic `run` says of interest here. */
data class HostRun(
    val running: Boolean = false,
    val ready: Boolean = false,
    val suspended: Boolean = false,
    val network: HostNetwork? = null,
    @SerializedName("can_resume") val canResume: Boolean = false,
) {
    val isPaused get() = running && suspended

    /** A paused one is not ready, but for a VPN the system keeps up. */
    val isSettled get() = ready == running || isPaused
}

data class HostNetwork(val kind: String = "", val ssid: String? = null)

data class HostNotice(val id: Long, val text: String)

/** The host's topic `ground`: the step it waits for. */
data class Asked(
    val id: Long = 0,
    val ask: String = "",
    val quiet: Boolean = false,
    /** The service is to stay, so that the app may go on in the background, without its VPN. */
    val paused: Boolean = false,
    val options: VpnOptions? = null,
)

/** One of what the host's topic `system_work` lists: a download, or the [id] of the one to install. */
data class Wanted(val id: String = "", val download: SystemDownload? = null, val install: String? = null)

data class SystemDownload(
    val url: String = "",
    val path: String = "",
    @SerializedName("user_agent") val userAgent: String = "",
)
