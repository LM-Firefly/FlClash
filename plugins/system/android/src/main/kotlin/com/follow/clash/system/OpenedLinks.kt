package com.follow.clash.system

import android.content.Intent
import android.os.Bundle
import com.follow.clash.system.generated.LinksApi
import com.follow.clash.system.generated.LinksError
import com.follow.clash.system.generated.LinksListener
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.PluginRegistry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/** The links the activity is opened with, held until Dart takes them. */
internal class OpenedLinks(private val messenger: BinaryMessenger) : LinksApi, ActivityAware,
    PluginRegistry.NewIntentListener, ActivityPluginBinding.OnSaveInstanceStateListener {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    private val listener = LinksListener(messenger)

    private val held = mutableListOf<String>()

    private var taken = false

    private var activityBinding: ActivityPluginBinding? = null

    private var launchIntent: Intent? = null

    init {
        LinksApi.setUp(messenger, this)
    }

    fun close() {
        LinksApi.setUp(messenger, null)
        scope.cancel()
    }

    override fun take(): List<String> {
        taken = true
        return held.toList().also { held.clear() }
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        attach(binding)
        launchIntent = binding.activity.intent
    }

    override fun onSaveInstanceState(bundle: Bundle) {}

    // Only an activity Android rebuilds after its process died gets saved state,
    // and it comes back with the intent that first opened it.
    override fun onRestoreInstanceState(bundle: Bundle?) {
        val intent = launchIntent ?: return
        launchIntent = null
        if (bundle == null) {
            receive(intent)
        }
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = attach(binding)

    override fun onDetachedFromActivityForConfigChanges() = detach()

    override fun onDetachedFromActivity() = detach()

    override fun onNewIntent(intent: Intent): Boolean = receive(intent)

    private fun attach(binding: ActivityPluginBinding) {
        detach()
        activityBinding = binding
        binding.addOnNewIntentListener(this)
        binding.addOnSaveStateListener(this)
    }

    private fun detach() {
        activityBinding?.removeOnNewIntentListener(this)
        activityBinding?.removeOnSaveStateListener(this)
        activityBinding = null
    }

    // Recents relaunches an activity with the intent that first opened it.
    private fun receive(intent: Intent?): Boolean {
        if (intent?.action != Intent.ACTION_VIEW ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        ) {
            return false
        }
        val link = intent.dataString ?: return false
        deliver(link)
        return true
    }

    private fun deliver(link: String) {
        if (!taken) {
            held.add(link)
            return
        }
        scope.launch {
            try {
                listener.opened(link)
            } catch (_: LinksError) {
                held.add(link)
            }
        }
    }
}
