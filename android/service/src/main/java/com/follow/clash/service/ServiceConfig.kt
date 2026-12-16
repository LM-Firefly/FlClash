package com.follow.clash.service

import com.follow.clash.service.models.NotificationParams
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow

object ServiceConfig {
    private val mutableNotificationParams = MutableStateFlow(NotificationParams())
    private val mutableNotificationLiveUpdate = MutableStateFlow(false)
    private val mutableMitm = MutableStateFlow(false)

    val notificationParams = mutableNotificationParams.asStateFlow()

    val notificationLiveUpdate = mutableNotificationLiveUpdate.asStateFlow()

    val mitm = mutableMitm.asStateFlow()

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
