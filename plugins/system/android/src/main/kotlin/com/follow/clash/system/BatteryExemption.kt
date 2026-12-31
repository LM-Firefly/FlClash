package com.follow.clash.system

import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.database.ContentObserver
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.net.toUri
import com.follow.clash.common.registerReceiverCompat
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge

// Hidden in PowerManager, yet broadcast to registered receivers as the allowlist changes.
private const val ACTION_POWER_SAVE_WHITELIST_CHANGED = "android.os.action.POWER_SAVE_WHITELIST_CHANGED"

private const val MILLET_NO_RESTRICT_APP = "MILLET_NO_RESTRICT_APP"

private const val POWERKEEPER = "com.miui.powerkeeper"

internal fun isListed(packages: String?, name: String): Boolean =
    packages?.split(',')?.any { it.trim() == name } == true

internal class BatteryExemption(
    private val context: Context,
    private val requests: ActivityRequests,
    private val code: Int,
) {
    private val isXiaomi = Build.MANUFACTURER.equals("xiaomi", ignoreCase = true)

    private val returns = MutableSharedFlow<Unit>(extraBufferCapacity = 1)

    val exempt: Flow<Boolean> = merge(changes(), returns).map { isExempt() }.distinctUntilChanged()

    suspend fun request() {
        if (isExempt()) return
        requests.visit(code, if (isXiaomi) saverPages() else exemptionPages())
        returns.tryEmit(Unit)
    }

    private fun changes(): Flow<Unit> = callbackFlow {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                trySend(Unit)
            }
        }
        val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) {
                trySend(Unit)
            }
        }
        context.registerReceiverCompat(receiver, IntentFilter(ACTION_POWER_SAVE_WHITELIST_CHANGED))
        context.contentResolver.registerContentObserver(
            Settings.System.getUriFor(MILLET_NO_RESTRICT_APP),
            false,
            observer,
        )
        trySend(Unit)
        awaitClose {
            context.unregisterReceiver(receiver)
            context.contentResolver.unregisterContentObserver(observer)
        }
    }

    // On Xiaomi the allowlist neither stops PowerKeeper freezing the app nor keeps a running VPN in it;
    // the battery saver's "No restrictions" follows the user's choice.
    private fun isExempt(): Boolean {
        if (isXiaomi) return isListed(unrestricted(), context.packageName)
        return context.getSystemService(PowerManager::class.java)
            ?.isIgnoringBatteryOptimizations(context.packageName) ?: false
    }

    private fun unrestricted(): String? = try {
        Settings.System.getString(context.contentResolver, MILLET_NO_RESTRICT_APP)
    } catch (_: SecurityException) {
        null
    }

    @SuppressLint("BatteryLife")
    private fun exemptionPages(): List<Intent> = listOf(
        // VPN continuity is the user-requested core function, so the direct exemption is intentional.
        Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, "package:${context.packageName}".toUri()),
        // Some ROMs drop the direct prompt; the allowlist page still lets the user exempt the app.
        Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
    )

    private fun saverPages(): List<Intent> = listOf(
        Intent()
            .setComponent(ComponentName(POWERKEEPER, "$POWERKEEPER.ui.HiddenAppsConfigActivity"))
            .putExtra("package_name", context.packageName)
            .putExtra("package_label", context.applicationInfo.loadLabel(context.packageManager).toString()),
        appDetails(context),
    )
}
