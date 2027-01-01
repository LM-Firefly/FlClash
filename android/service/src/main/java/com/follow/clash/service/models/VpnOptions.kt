package com.follow.clash.service.models

import com.follow.clash.common.AccessControlMode

data class AccessControlProps(
    val enable: Boolean,
    val mode: AccessControlMode,
    val acceptList: List<String>,
    val rejectList: List<String>,
)

data class VpnOptions(
    val enable: Boolean,
    val accessControlProps: AccessControlProps,
    val allowBypass: Boolean,
    val proxyHost: String? = null,
    val proxyPort: Int = 0,
    val bypassDomain: List<String>,
    val tunnel: TunnelNetwork,
)
