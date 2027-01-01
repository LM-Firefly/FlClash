package com.follow.clash.system

import android.Manifest
import android.content.pm.PackageManager
import androidx.core.content.ContextCompat
import com.follow.clash.common.GlobalState
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** The location permissions held, read here so that a start with no window knows them too. */
object LocationGrants {
    private val state by lazy { MutableStateFlow(read()) }

    val held: StateFlow<List<String>>
        get() = state

    internal fun refresh() {
        state.value = read()
    }

    private fun read() = listOf(
        Manifest.permission.ACCESS_FINE_LOCATION,
        Manifest.permission.ACCESS_BACKGROUND_LOCATION,
    ).filter {
        ContextCompat.checkSelfPermission(GlobalState.application, it) == PackageManager.PERMISSION_GRANTED
    }
}
