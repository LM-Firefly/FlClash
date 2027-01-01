package com.follow.clash.plugins

import com.follow.clash.HostLink
import com.follow.clash.common.Components
import com.follow.clash.service.ServiceConfig
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class ServiceChannel(
    messenger: BinaryMessenger,
    private val onPluginCall: MethodChannel.MethodCallHandler,
) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, NAME)

    init {
        channel.setMethodCallHandler(this)
    }

    fun detach() = channel.setMethodCallHandler(null)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "leaveHost" -> {
                HostLink.leave()
                result.success(null)
            }
            "usageDirectory" -> result.success(HostLink.keptUsage.path)
            "updateDirectory" -> result.success(HostLink.updates?.path)
            "setNotificationLiveUpdate" -> {
                ServiceConfig.updateNotificationLiveUpdate(call.arguments == true)
                result.success(null)
            }
            else -> onPluginCall.onMethodCall(call, result)
        }
    }

    companion object {
        val NAME = "${Components.PACKAGE_NAME}/service"
    }
}
