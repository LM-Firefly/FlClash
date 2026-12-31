package com.follow.clash.common

/** Every plugin on the activity sees every result, so each holds codes of its own. */
object RequestCodes {
    const val SYSTEM_FIRST = 0x5300
    val SYSTEM = SYSTEM_FIRST..0x53FF
    val VPN_CONSENT = 0x7C00..0x7CFF
}
