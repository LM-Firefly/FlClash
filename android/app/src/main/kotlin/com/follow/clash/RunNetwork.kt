package com.follow.clash

import android.net.ConnectivityManager
import com.follow.clash.common.GlobalState
import com.follow.clash.plugins.DefaultNetworkWatcher
import com.follow.clash.service.NetworkKind
import com.follow.clash.service.NetworkObserver
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.buffer
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map

internal data class CurrentNetwork(val handle: Long, val kind: NetworkKind?)

/** A Wi-Fi without an [ssid] is one whose name cannot be read. */
internal data class RunNetwork(val kind: NetworkKind?, val ssid: String? = null) {
    val params get() = mapOf("kind" to kind?.name?.lowercase(Locale.ROOT), "ssid" to ssid)
}

@OptIn(ExperimentalCoroutinesApi::class)
internal fun runNetworks(
    current: Flow<CurrentNetwork?>,
    readsNames: Flow<Boolean>,
    namesOf: (Long) -> Flow<String?>,
): Flow<RunNetwork> = combine(current.distinctUntilChanged(), readsNames.distinctUntilChanged(), ::Pair)
    .flatMapLatest { (network, reads) ->
        if (network?.kind == NetworkKind.WIFI && reads) {
            namesOf(network.handle).map { RunNetwork(NetworkKind.WIFI, it) }
        } else {
            flowOf(RunNetwork(network?.kind))
        }
    }
    .distinctUntilChanged()

internal val currentNetworks: Flow<CurrentNetwork?> = callbackFlow {
    val changed: () -> Unit = {
        trySend(NetworkObserver.physical?.let { CurrentNetwork(it.network.networkHandle, it.kind) })
    }
    NetworkObserver.addListener(changed)
    changed()
    awaitClose { NetworkObserver.removeListener(changed) }
}.conflate()

/** Two alike are two networks, so none is dropped. */
internal val defaultNetworks: Flow<Map<String, Boolean>> = callbackFlow {
    val watcher = GlobalState.application.getSystemService(ConnectivityManager::class.java)
        ?.let { DefaultNetworkWatcher(it) { report -> trySend(report) } }
    watcher?.start()
    awaitClose { watcher?.stop() }
}.buffer(Channel.UNLIMITED).flowOn(Dispatchers.Main)
