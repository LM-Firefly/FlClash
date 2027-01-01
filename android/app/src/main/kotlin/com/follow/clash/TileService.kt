package com.follow.clash

import android.annotation.SuppressLint
import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import com.follow.clash.common.QuickAction
import com.follow.clash.common.quickIntent
import com.follow.clash.common.toPendingIntent
import com.follow.clash.models.SharedState
import com.follow.clash.service.R as ServiceR
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

class TileService : android.service.quicksettings.TileService() {
    private var scope: CoroutineScope? = null

    override fun onStartListening() {
        super.onStartListening()
        scope?.cancel()
        scope = CoroutineScope(SupervisorJob() + Dispatchers.Main).also { scope ->
            scope.launch {
                ServiceState.tile.collect { (look, texts) -> updateTile(look, texts) }
            }
        }
    }

    // Always route through QuickActionActivity: startActivityAndCollapse is
    // what closes the shade, so toggling the service in place would leave
    // the panel open after a tap.
    override fun onClick() {
        super.onClick()
        openQuickAction()
    }

    override fun onStopListening() {
        scope?.cancel()
        scope = null
        super.onStopListening()
    }

    // Never unavailable, which takes no taps: one cancels a start that waits for the user.
    private fun updateTile(look: TileLook, texts: SharedState) {
        qsTile?.apply {
            state = if (look == TileLook.RUNNING) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
            val image = if (look == TileLook.PAUSED) ServiceR.drawable.ic_paused else ServiceR.drawable.ic
            icon = Icon.createWithResource(this@TileService, image)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                subtitle = when (look) {
                    TileLook.RUNNING -> texts.running
                    TileLook.PAUSED -> texts.suspended
                    TileLook.STOPPED -> texts.notRunning
                }
            }
            updateTile()
        }
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun openQuickAction() {
        val intent = QuickAction.TOGGLE.quickIntent
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(intent.toPendingIntent)
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }
}
