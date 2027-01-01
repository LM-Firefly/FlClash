package com.follow.clash

import android.Manifest
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.Build
import androidx.annotation.RequiresApi
import com.follow.clash.common.GlobalState
import com.follow.clash.system.LocationGrants
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.channels.ProducerScope
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.transformWhile

internal object WifiNames {
    private val application get() = GlobalState.application

    /** Null while it cannot be read. A network keeps its name, so the first one read is the last. */
    @OptIn(ExperimentalCoroutinesApi::class)
    fun of(handle: Long): Flow<String?> = LocationGrants.held.flatMapLatest { held ->
        if (Manifest.permission.ACCESS_FINE_LOCATION in held) read(handle) else flowOf(null)
    }

    private fun read(handle: Long): Flow<String?> = callbackFlow {
        val connectivity = application.getSystemService(ConnectivityManager::class.java)
        val request = NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI).build()
        val callback = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) named(handle) else connected(handle)
        connectivity.registerNetworkCallback(request, callback)
        awaitClose { connectivity.unregisterNetworkCallback(callback) }
    }.catch { error ->
        GlobalState.log("Unable to read the Wi-Fi's name: $error")
        emit(null)
    }.transformWhile { name ->
        emit(name)
        name == null
    }

    @RequiresApi(Build.VERSION_CODES.S)
    private fun ProducerScope<String?>.named(handle: Long) =
        object : ConnectivityManager.NetworkCallback(FLAG_INCLUDE_LOCATION_INFO) {
            override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
                if (network.networkHandle == handle) {
                    trySend(ssidOf((capabilities.transportInfo as? WifiInfo)?.ssid))
                }
            }
        }

    private fun ProducerScope<String?>.connected(handle: Long) =
        object : ConnectivityManager.NetworkCallback() {
            private val wifi = application.getSystemService(WifiManager::class.java)

            override fun onAvailable(network: Network) = tell(network)

            override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) = tell(network)

            @Suppress("DEPRECATION")
            private fun tell(network: Network) {
                if (network.networkHandle == handle) trySend(ssidOf(wifi?.connectionInfo?.ssid))
            }
        }
}

/** Null for what the system says in place of a name it withholds. */
internal fun ssidOf(told: String?): String? =
    told?.removeSurrounding("\"")?.takeIf { it.isNotEmpty() && it != WifiManager.UNKNOWN_SSID && it != "0x" }
