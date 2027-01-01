package com.follow.clash.service.modules

import android.app.Notification.FOREGROUND_SERVICE_IMMEDIATE
import android.app.Service
import android.app.Service.STOP_FOREGROUND_REMOVE
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.getSystemService
import com.follow.clash.common.Components
import com.follow.clash.common.GlobalState
import com.follow.clash.common.QuickAction
import com.follow.clash.common.ensureNotificationChannel
import com.follow.clash.common.quickIntent
import com.follow.clash.common.receiveBroadcastFlow
import com.follow.clash.common.startForeground
import com.follow.clash.common.toPendingIntent
import com.follow.clash.service.R
import com.follow.clash.service.ServiceConfig
import com.follow.clash.service.idleTraffic
import com.follow.clash.service.speedTexts
import com.follow.clash.service.models.NotificationParams
import com.follow.clash.service.models.Traffic
import com.follow.clash.service.models.chipSpeedText
import com.follow.clash.service.models.speedText
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.launch

private data class ExtendedNotificationParams(
    val title: String,
    val stopText: String,
    val showStopAction: Boolean,
    val speedText: String,
    val chipText: String,
    val liveUpdate: Boolean,
    val isPaused: Boolean,
    val resumeText: String?,
)

private fun NotificationParams.extended(traffic: Traffic, liveUpdate: Boolean) = ExtendedNotificationParams(
    title = pause?.title ?: title,
    stopText = stopText,
    showStopAction = showStopAction,
    speedText = pause?.text ?: traffic.speedText,
    chipText = traffic.chipSpeedText,
    liveUpdate = liveUpdate,
    isPaused = pause != null,
    resumeText = pause?.resumeText,
)

@OptIn(ExperimentalCoroutinesApi::class)
internal class NotificationModule(
    private val service: Service,
    private val scope: CoroutineScope,
) : ServiceModule {
    override fun start() {
        service.ensureNotificationChannel()
        update(ServiceConfig.notificationParams.value.extended(idleTraffic, ServiceConfig.notificationLiveUpdate.value))
        scope.launch {
            // Some ROMs, vivo's among them, drop updates posted behind the
            // keyguard, so unlocking restarts the loop to post once more.
            // SystemUI, an app, sends USER_PRESENT, which a receiver that is
            // not exported never gets; all three actions are protected.
            service.receiveBroadcastFlow(exported = true) {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
                addAction(Intent.ACTION_USER_PRESENT)
            }.map { intent ->
                intent.action != Intent.ACTION_SCREEN_OFF
            }.onStart {
                emit(isScreenOn())
            }.collectLatest { screenOn ->
                if (!screenOn) return@collectLatest
                val params = ServiceConfig.notificationParams
                val speed = params.map { current -> current.onlyStatisticsProxy.takeIf { current.pause == null } }
                    .distinctUntilChanged()
                    .flatMapLatest { of -> of?.let(::speedTexts) ?: flowOf(idleTraffic) }
                combine(speed, params, ServiceConfig.notificationLiveUpdate) { traffic, current, liveUpdate -> current.extended(traffic, liveUpdate) }
                .distinctUntilChanged()
                .collect(::update)
            }
        }
    }

    private fun isScreenOn() =
        service.getSystemService<PowerManager>()?.isInteractive ?: true

    private val notificationBuilder: NotificationCompat.Builder by lazy {
        val intent = Intent().setComponent(Components.mainActivity)

        NotificationCompat.Builder(
            service,
            GlobalState.NOTIFICATION_CHANNEL,
        ).apply {
            setContentTitle("FlClash")
            setContentIntent(intent.toPendingIntent)
            setPriority(NotificationCompat.PRIORITY_LOW)
            setCategory(NotificationCompat.CATEGORY_SERVICE)
            setOngoing(true)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                foregroundServiceBehavior = FOREGROUND_SERVICE_IMMEDIATE
            }
            setShowWhen(true)
            setOnlyAlertOnce(true)
        }
    }

    private val resumeIntent by lazy { QuickAction.RESUME.quickIntent.toPendingIntent }
    private val stopIntent by lazy { QuickAction.STOP.quickIntent.toPendingIntent }

    private fun update(params: ExtendedNotificationParams) {
        service.startForeground(
            with(notificationBuilder) {
                setSmallIcon(if (params.isPaused) R.drawable.ic_paused else R.drawable.ic_service)
                setContentTitle(params.title)
                setContentText(params.speedText)
                setStyle(NotificationCompat.BigTextStyle().bigText(params.speedText))
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA) {
                    setRequestPromotedOngoing(params.liveUpdate)
                    setShortCriticalText(params.chipText)
                }
                clearActions()
                params.resumeText?.let { addAction(0, it, resumeIntent) }
                if (params.showStopAction) {
                    addAction(0, params.stopText, stopIntent)
                }
                build()
            },
        )
    }

    override fun stop() {
        service.stopForeground(STOP_FOREGROUND_REMOVE)
    }
}
