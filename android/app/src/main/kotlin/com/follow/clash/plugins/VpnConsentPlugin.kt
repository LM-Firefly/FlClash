package com.follow.clash.plugins

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import com.follow.clash.VpnConsentRequest
import com.follow.clash.common.GlobalState
import com.follow.clash.onMainThread
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry

internal class VpnConsentPlugin : FlutterPlugin, ActivityAware, PluginRegistry.ActivityResultListener {
    private val consent = VpnConsent(::onMainThread, ::show)

    private var binding: ActivityPluginBinding? = null

    fun request(request: VpnConsentRequest) = onMainThread { consent.request(request) }

    private fun show(requestCode: Int): VpnPreparation {
        val intent = VpnService.prepare(GlobalState.application) ?: return VpnPreparation.Granted
        val activity = binding?.activity ?: return VpnPreparation.Unavailable
        @Suppress("DEPRECATION")
        activity.startActivityForResult(intent, requestCode)
        return VpnPreparation.Shown { activity.finishActivity(requestCode) }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean =
        consent.onResult(requestCode, resultCode == Activity.RESULT_OK)

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {}

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) = consent.close()

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addActivityResultListener(this)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() {
        binding?.removeActivityResultListener(this)
        binding = null
    }

    override fun onDetachedFromActivity() {
        consent.close()
        onDetachedFromActivityForConfigChanges()
    }
}
