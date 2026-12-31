package com.follow.clash

import java.util.concurrent.atomic.AtomicBoolean

internal class VpnConsentRequest(private val answer: (Boolean) -> Unit) {
    private val settled = AtomicBoolean()

    @Volatile
    private var onOver: () -> Unit = {}

    val isLive: Boolean
        get() = !settled.get()

    /** [action] runs when the request ends, on the ending thread, and may run twice. */
    fun whenOver(action: () -> Unit) {
        onOver = action
        if (!isLive) action()
    }

    fun settle(granted: Boolean) {
        if (!settled.compareAndSet(false, true)) return
        onOver()
        answer(granted)
    }
}
