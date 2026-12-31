package com.follow.clash.service.modules

import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.PowerManager
import androidx.core.content.getSystemService
import com.follow.clash.common.registerReceiverCompat
import com.follow.clash.core.Core
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

internal class IdleModeModule(
    private val service: Service,
    private val scope: CoroutineScope,
) : ServiceModule {
    private val power = service.getSystemService<PowerManager>()

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) =
            scope.onIdleMode(power?.isDeviceIdleMode == true, Core::closeIdle)
    }

    override fun start() {
        service.registerReceiverCompat(receiver, IntentFilter(PowerManager.ACTION_DEVICE_IDLE_MODE_CHANGED))
    }

    override fun stop() = service.unregisterReceiver(receiver)
}

/** [isIdle] is read as the broadcast arrives: by the time [close] runs the device may be awake again. */
internal fun CoroutineScope.onIdleMode(isIdle: Boolean, close: () -> Unit) {
    if (isIdle) launch { close() }
}
