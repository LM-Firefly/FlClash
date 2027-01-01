package com.follow.clash.system

import android.app.Activity
import android.app.ActivityManager
import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.provider.Settings
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import androidx.core.view.OnApplyWindowInsetsListener
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.follow.clash.common.QuickAction
import com.follow.clash.common.quickIntent
import com.follow.clash.common.shortcutId
import com.follow.clash.system.generated.DeviceApi
import com.follow.clash.system.generated.DeviceInfo
import com.follow.clash.system.generated.LastExit
import io.flutter.embedding.engine.plugins.FlutterPlugin
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException

/** The name the user gave the device, when there is one, then its model. */
fun deviceNames(context: Context): List<String> = listOfNotNull(
    Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME),
    Build.MODEL,
)

internal class Device(
    private val binding: FlutterPlugin.FlutterPluginBinding,
    private val currentActivity: () -> Activity?,
) : DeviceApi {
    private val context: Context = binding.applicationContext

    // Some boxes skip the leanback feature but still run the television UI mode.
    @Suppress("DEPRECATION")
    private val television by lazy {
        val manager = context.packageManager
        manager.hasSystemFeature(PackageManager.FEATURE_TELEVISION) ||
            manager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            context.getSystemService(UiModeManager::class.java)?.currentModeType ==
            Configuration.UI_MODE_TYPE_TELEVISION
    }

    private val keyboardFloats = MutableStateFlow(false)

    // A TV keyboard floats over the app and reports a zero-height IME inset.
    private val insetsListener = OnApplyWindowInsetsListener { view, insets ->
        val ime = WindowInsetsCompat.Type.ime()
        keyboardFloats.value = insets.isVisible(ime) && insets.getInsets(ime).bottom == 0
        ViewCompat.onApplyWindowInsets(view, insets)
    }

    init {
        DeviceApi.setUp(binding.binaryMessenger, this)
    }

    fun close() = DeviceApi.setUp(binding.binaryMessenger, null)

    fun attach(activity: Activity) {
        if (television) ViewCompat.setOnApplyWindowInsetsListener(activity.window.decorView, insetsListener)
    }

    fun detach(activity: Activity) {
        if (!television) return
        ViewCompat.setOnApplyWindowInsetsListener(activity.window.decorView, null)
        keyboardFloats.value = false
    }

    override fun floatingKeyboard(): Flow<Boolean> = keyboardFloats

    override suspend fun info(): DeviceInfo = withContext(Dispatchers.IO) {
        DeviceInfo(Build.VERSION.SDK_INT.toLong(), television)
    }

    override suspend fun names(): List<String> = withContext(Dispatchers.IO) { deviceNames(context) }

    override suspend fun lastExit(): LastExit? = withContext(Dispatchers.IO) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return@withContext null
        val manager = context.getSystemService(ActivityManager::class.java)
        runCatching { manager?.getHistoricalProcessExitReasons(context.packageName, ANY_PID, EVERY_RECORD) }
            .getOrNull()
            ?.firstOrNull { it.processName == context.packageName }
            ?.let { LastExit(it.reason.toLong(), it.timestamp, it.description) }
    }

    override suspend fun extractAsset(asset: String, path: String) = withContext(Dispatchers.IO) {
        val partial = File("$path.part")
        context.assets.open(binding.flutterAssets.getAssetFilePathByName(asset)).use { input ->
            partial.outputStream().use { output -> input.copyTo(output, 1 shl 16) }
        }
        if (!partial.renameTo(File(path))) {
            throw IOException("Unable to move $asset to $path")
        }
    }

    override fun moveToBack() {
        currentActivity()?.moveTaskToBack(true)
    }

    @Suppress("DEPRECATION")
    override fun hideFromRecents(hidden: Boolean) {
        val taskId = currentActivity()?.taskId ?: return
        val task = context.getSystemService(ActivityManager::class.java)?.appTasks?.firstOrNull {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                it.taskInfo?.taskId == taskId
            } else {
                it.taskInfo?.id == taskId
            }
        }
        task?.setExcludeFromRecents(hidden)
    }

    // Plain circles, not adaptive icons: an adaptive shortcut icon takes the
    // launcher's own mask, which is a square on many devices.
    override fun setShortcuts(start: String, stop: String, toggle: String) {
        val shortcuts = listOf(
            Triple(QuickAction.START, start, R.drawable.ic_shortcut_start),
            Triple(QuickAction.STOP, stop, R.drawable.ic_shortcut_stop),
            Triple(QuickAction.TOGGLE, toggle, R.drawable.ic_shortcut_toggle),
        ).mapIndexed { rank, (action, label, icon) ->
            ShortcutInfoCompat.Builder(context, action.shortcutId)
                .setShortLabel(label)
                .setIcon(IconCompat.createWithResource(context, icon))
                .setIntent(action.quickIntent)
                .setRank(rank)
                .build()
        }
        ShortcutManagerCompat.setDynamicShortcuts(context, shortcuts)
    }

    private companion object {
        const val ANY_PID = 0
        const val EVERY_RECORD = 0
    }
}
