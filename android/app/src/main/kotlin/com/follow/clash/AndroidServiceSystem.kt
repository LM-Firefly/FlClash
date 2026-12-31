package com.follow.clash

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.net.VpnService as SystemVpnService
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import com.follow.clash.common.GlobalState
import com.follow.clash.common.intent
import com.follow.clash.plugins.VpnConsentPlugin
import com.follow.clash.service.ManagedService
import com.follow.clash.service.ProxyService
import com.follow.clash.service.VpnService
import com.follow.clash.system.PermissionAnswer
import com.follow.clash.system.SystemPlugin
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlin.coroutines.resume

/** The two are there while the user can be asked. */
internal class AndroidServiceSystem(
    private val permissions: () -> SystemPlugin?,
    private val vpnConsent: () -> VpnConsentPlugin?,
) : ServiceSystem {
    override suspend fun askToStart(): PermissionAnswer? {
        val permissions = permissions() ?: return null
        val answer = permissions.requestNotifications()
        if (answer != PermissionAnswer.ABANDONED) permissions.requestLocalNetwork()
        return answer
    }

    override suspend fun mayOpenVpn(quiet: Boolean): Boolean {
        val plugin = vpnConsent()?.takeUnless { quiet }
            ?: return SystemVpnService.prepare(GlobalState.application) == null
        return suspendCancellableCoroutine { answer ->
            val consent = VpnConsentRequest { granted -> if (answer.isActive) answer.resume(granted) }
            answer.invokeOnCancellation { consent.settle(false) }
            plugin.request(consent)
        }
    }

    override fun binding(vpn: Boolean, onLost: (String) -> Unit): ServiceBinding =
        ManagedServiceBinding(if (vpn) VpnService::class.intent else ProxyService::class.intent, onLost)

    override fun stopServices() {
        listOf(VpnService::class.intent, ProxyService::class.intent).forEach { intent ->
            runCatching { GlobalState.application.stopService(intent) }
                .onFailure { error ->
                    GlobalState.log("Unable to stop ${intent.component?.className}: $error")
                }
        }
    }
}

private class ManagedServiceBinding(
    private val intent: Intent,
    private val onDisconnected: (String) -> Unit,
) : ServiceConnection, ServiceBinding {
    private val serviceState = MutableStateFlow<Result<ManagedService>?>(null)
    private var isBound = false

    override suspend fun bind(): ManagedService {
        withContext(Dispatchers.Main.immediate) {
            serviceState.value = null
            isBound = GlobalState.application.bindService(
                intent,
                this@ManagedServiceBinding,
                Context.BIND_AUTO_CREATE,
            )
            check(isBound) { "bindService() failed" }
        }
        return withTimeout(CONNECTION_TIMEOUT_MILLIS) { serviceState.filterNotNull().first().getOrThrow() }
    }

    override val connected: ManagedService?
        get() = serviceState.value?.getOrNull()

    override fun unbind() {
        serviceState.value = null
        if (!isBound) return
        isBound = false
        mainHandler.post {
            runCatching { GlobalState.application.unbindService(this) }
                .onFailure { GlobalState.log("Unable to unbind background service: $it") }
        }
    }

    override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
        runCatching {
            when (binder) {
                is VpnService.LocalBinder -> binder.service
                is ProxyService.LocalBinder -> binder.service
                null -> error("Binder is empty")
                else -> error("Unsupported service binder: ${binder.javaClass.name}")
            }
        }.onSuccess { service ->
            serviceState.value = Result.success(service)
        }.onFailure { error ->
            disconnect(error.message.orEmpty())
        }
    }

    override fun onServiceDisconnected(name: ComponentName?) {
        disconnect("Service disconnected")
    }

    override fun onBindingDied(name: ComponentName?) {
        disconnect("Service binding died")
    }

    override fun onNullBinding(name: ComponentName?) {
        disconnect("Service returned an empty binder")
    }

    private fun disconnect(message: String) {
        serviceState.value = Result.failure(IllegalStateException(message))
        onDisconnected(message)
    }

    private companion object {
        const val CONNECTION_TIMEOUT_MILLIS = 5_000L
        val mainHandler by lazy { Handler(Looper.getMainLooper()) }
    }
}
