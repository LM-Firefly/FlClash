package com.follow.clash.system

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.net.toUri
import com.follow.clash.common.RequestCodes
import com.follow.clash.system.generated.PermissionsApi
import com.follow.clash.system.generated.WifiNamePermission
import io.flutter.plugin.common.BinaryMessenger
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.withContext

enum class PermissionAnswer {
    GRANTED,
    DENIED,
    NO_ACTIVITY,

    /** The activity went before the user answered. */
    ABANDONED,
}

internal fun appDetails(context: Context) =
    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, "package:${context.packageName}".toUri())

internal class Permissions(
    private val messenger: BinaryMessenger,
    private val context: Context,
    private val requests: ActivityRequests,
    private val packages: PackageResolver,
) : PermissionsApi {
    private val battery = BatteryExemption(context, requests, BATTERY)

    private val wifiNames = WifiNameAccess(context, requests, LOCATION, BACKGROUND_LOCATION)

    private val answered = mutableSetOf<String>()

    init {
        PermissionsApi.setUp(messenger, this)
    }

    fun close() = PermissionsApi.setUp(messenger, null)

    suspend fun requestNotifications(): PermissionAnswer =
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            PermissionAnswer.GRANTED
        } else {
            askOnce(NOTIFICATIONS, Manifest.permission.POST_NOTIFICATIONS)
        }

    /** Android 17 drops traffic between the app and the local network until the user grants this. */
    override suspend fun requestLocalNetwork(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.CINNAMON_BUN ||
            askOnce(LOCAL_NETWORK, Manifest.permission.ACCESS_LOCAL_NETWORK) == PermissionAnswer.GRANTED

    private suspend fun askOnce(code: Int, name: String): PermissionAnswer = withContext(Dispatchers.Main.immediate) {
        when {
            ContextCompat.checkSelfPermission(context, name) == PackageManager.PERMISSION_GRANTED ->
                PermissionAnswer.GRANTED

            name in answered -> PermissionAnswer.DENIED
            else -> when (val outcome = requests.ask(code, listOf(name)) { answered += name }) {
                is Outcome.Answered ->
                    if (name in outcome.granted) PermissionAnswer.GRANTED else PermissionAnswer.DENIED

                Outcome.NoActivity -> PermissionAnswer.NO_ACTIVITY
                Outcome.Abandoned -> PermissionAnswer.ABANDONED
            }
        }
    }

    override suspend fun mayListApps(): Boolean =
        withContext(Dispatchers.IO) { packages.hasInstalledAppsPermission() }

    override suspend fun requestListApps(): Boolean {
        if (packages.hasInstalledAppsPermission()) {
            packages.invalidate()
            return true
        }
        val outcome = requests.ask(LIST_APPS, listOf(PackageResolver.GET_INSTALLED_APPS)) { granted ->
            if (granted.isNotEmpty()) packages.invalidate()
        }
        return outcome is Outcome.Answered && outcome.granted.isNotEmpty()
    }

    override fun batteryExempt(): Flow<Boolean> = battery.exempt

    override suspend fun requestBatteryExemption() = battery.request()

    override fun wifiName(): WifiNamePermission = wifiNames.check()

    override suspend fun requestWifiName(): WifiNamePermission = wifiNames.request()

    override fun openAppSettings(): Boolean = open(appDetails(context))

    override fun openInstallSettings(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
        open(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, "package:${context.packageName}".toUri()))

    private fun open(page: Intent): Boolean {
        val activity = requests.activity ?: return false
        return runCatching { activity.startActivity(page) }.isSuccess
    }

    private companion object {
        const val LIST_APPS = RequestCodes.SYSTEM_FIRST
        const val NOTIFICATIONS = RequestCodes.SYSTEM_FIRST + 1
        const val LOCAL_NETWORK = RequestCodes.SYSTEM_FIRST + 2
        const val LOCATION = RequestCodes.SYSTEM_FIRST + 3
        const val BACKGROUND_LOCATION = RequestCodes.SYSTEM_FIRST + 4
        const val BATTERY = RequestCodes.SYSTEM_FIRST + 5
    }
}
