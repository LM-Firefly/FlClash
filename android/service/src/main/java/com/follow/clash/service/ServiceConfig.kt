package com.follow.clash.service

import android.content.Context
import androidx.core.content.edit
import com.follow.clash.common.GlobalState
import com.follow.clash.service.models.NotificationParams
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow

private const val ALWAYS_ON = "always_on"

object ServiceConfig {
    private val mutableNotificationParams = MutableStateFlow(NotificationParams())
    private val mutableNotificationLiveUpdate = MutableStateFlow(false)
    private val mutableMitm = MutableStateFlow(false)

    val notificationParams = mutableNotificationParams.asStateFlow()

    val notificationLiveUpdate = mutableNotificationLiveUpdate.asStateFlow()

    val mitm = mutableMitm.asStateFlow()

    private val saved by lazy { GlobalState.application.getSharedPreferences("service", Context.MODE_PRIVATE) }
    private val mutableAlwaysOn by lazy { MutableStateFlow(saved.getBoolean(ALWAYS_ON, false)) }

    /**
     * The system keeps this app's VPN up, and may block what goes around it. Saved, as a start that is paused
     * at once has no VPN to ask the system about.
     */
    val alwaysOn get() = mutableAlwaysOn.asStateFlow()

    fun updateAlwaysOn(on: Boolean) {
        if (mutableAlwaysOn.value == on) return
        mutableAlwaysOn.value = on
        saved.edit { putBoolean(ALWAYS_ON, on) }
    }

    fun updateNotificationParams(params: NotificationParams) {
        mutableNotificationParams.value = params
    }

    fun updateNotificationLiveUpdate(enabled: Boolean) {
        mutableNotificationLiveUpdate.value = enabled
    }

    fun updateMitm(enabled: Boolean) {
        mutableMitm.value = enabled
    }
}
