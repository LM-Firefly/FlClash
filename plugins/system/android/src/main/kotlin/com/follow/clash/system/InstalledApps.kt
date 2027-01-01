package com.follow.clash.system

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import com.follow.clash.common.registerReceiverCompat
import com.follow.clash.system.generated.AndroidError
import com.follow.clash.system.generated.InstalledAppsApi
import com.follow.clash.system.generated.InstalledAppsListener
import io.flutter.plugin.common.BinaryMessenger
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray

internal class InstalledApps(
    private val messenger: BinaryMessenger,
    private val context: Context,
    private val packages: PackageResolver,
) : InstalledAppsApi {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    private val listener = InstalledAppsListener(messenger)

    private val icons = PackageIcons(context)

    private val changes = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.data?.schemeSpecificPart == context.packageName) return
            val addedByUpdate = intent.action == Intent.ACTION_PACKAGE_ADDED &&
                intent.getBooleanExtra(Intent.EXTRA_REPLACING, false)
            if (addedByUpdate) return
            packages.invalidate()
            scope.launch {
                try {
                    listener.changed()
                } catch (_: AndroidError) {
                    // Nobody shows the list.
                }
            }
        }
    }

    init {
        InstalledAppsApi.setUp(messenger, this)
        context.registerReceiverCompat(
            changes,
            IntentFilter().apply {
                addAction(Intent.ACTION_PACKAGE_ADDED)
                addAction(Intent.ACTION_PACKAGE_REPLACED)
                addAction(Intent.ACTION_PACKAGE_FULLY_REMOVED)
                addDataScheme("package")
            },
        )
    }

    fun close() {
        InstalledAppsApi.setUp(messenger, null)
        context.unregisterReceiver(changes)
        scope.cancel()
    }

    override fun all(callback: (Result<String>) -> Unit) = answer(callback) {
        JSONArray(packages.installedPackages.map(InstalledPackage::json))
    }

    override fun chinese(callback: (Result<String>) -> Unit) = answer(callback) {
        JSONArray(packages.getChinaPackageNames())
    }

    // Answered where it is made: the text of every app is long, and encoding it takes the thread it is answered on.
    private fun answer(callback: (Result<String>) -> Unit, list: () -> JSONArray) {
        scope.launch(Dispatchers.IO) { callback(runCatching { list().toString() }) }
    }

    override suspend fun iconFile(packageName: String): String =
        withContext(Dispatchers.IO) { icons.fileOf(packageName) }

    override suspend fun label(packageName: String): String? = withContext(Dispatchers.IO) {
        val manager = context.packageManager
        runCatching {
            manager.getPackageInfo(packageName, 0).applicationInfo?.loadLabel(manager)?.toString()
        }.getOrNull()
    }
}
