package com.follow.clash.plugins

import com.follow.clash.ServiceStateMachine
import com.follow.clash.StartFailure
import com.follow.clash.UsageCollector
import com.follow.clash.UsageSpool
import com.follow.clash.common.Components
import com.follow.clash.models.RunObservation
import com.follow.clash.models.SharedState
import com.follow.clash.service.models.VpnOptions
import com.google.gson.Gson
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

internal class ServiceChannel(
    messenger: BinaryMessenger,
    private val machine: ServiceStateMachine,
    private val scope: CoroutineScope,
    private val spool: () -> UsageSpool = { UsageCollector.spool },
    private val onPluginCall: MethodChannel.MethodCallHandler,
) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, NAME)
    private val gson = Gson()
    private var commandRevision = 0

    init {
        channel.setMethodCallHandler(this)
    }

    fun detach() = channel.setMethodCallHandler(null)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getRunTime" -> getRunTime(result)
            "syncState" -> syncState(call, result)
            "start" -> run(call, result, machine::requestStart)
            "restart" -> run(call, result, machine::requestRestart)
            "stop" -> stop(call, result)
            "setUsageRecording" -> setUsageRecording(call, result)
            "collectUsage" -> usageCall(result) {
                spool().collect()
                null
            }
            "listUsage" -> usageCall(result) { spool().kept() }
            "readUsage" -> usageCall(result) { spool().read(call.arguments as String) }
            "dropUsage" -> usageCall(result) {
                spool().discard(call.arguments as String)
                null
            }
            "clearUsage" -> usageCall(result) {
                spool().clear()
                null
            }
            else -> onPluginCall.onMethodCall(call, result)
        }
    }

    private fun getRunTime(result: MethodChannel.Result) {
        scope.launch {
            result.success(machine.awaitRunTime())
        }
    }

    private fun syncState(call: MethodCall, result: MethodChannel.Result) {
        val state = runCatching {
            gson.fromJson(call.arguments as? String, SharedState::class.java)
        }.getOrNull()
        if (state == null) {
            result.success("Invalid shared state")
            return
        }
        machine.applySharedState(state)
        result.success("")
    }

    // The options are parsed where the command arrives, so its request is claimed in call order.
    private fun run(
        call: MethodCall,
        result: MethodChannel.Result,
        request: (VpnOptions, () -> Unit) -> Deferred<RunObservation?>,
    ) {
        val options = runCatching {
            gson.fromJson(call.argument<String>("options"), VpnOptions::class.java)
        }.getOrNull()
        if (options == null) {
            result.error("INVALID_ARGUMENT", "A run command carries its options", null)
            return
        }
        val revision = call.argument<Int>("revision")
        val settled = request(options) { recordCommand(revision) }
        scope.launch { result.success(settled.await()?.let(gson::toJson)) }
    }

    private fun stop(call: MethodCall, result: MethodChannel.Result) {
        val revision = call.argument<Int>("revision")
        machine.requestStop { recordCommand(revision) }
        result.success(null)
    }

    private fun setUsageRecording(call: MethodCall, result: MethodChannel.Result) {
        val on = call.arguments as? Boolean
        if (on == null) {
            result.error("INVALID_ARGUMENT", "The recording switch is a boolean", null)
            return
        }
        val done = spool().accept(on)
        scope.launch(Dispatchers.IO) {
            runCatching { spool().applySwitches() }
            runCatching { done.await() }
                .onSuccess { result.success(null) }
                .onFailure { result.error("USAGE_SPOOL", it.message, null) }
        }
    }

    private fun usageCall(result: MethodChannel.Result, work: () -> Any?) {
        scope.launch(Dispatchers.IO) {
            runCatching(work)
                .onSuccess(result::success)
                .onFailure { result.error("USAGE_SPOOL", it.message, null) }
        }
    }

    fun reportUsageKept() {
        scope.launch(Dispatchers.Main) {
            spool().written.collect { channel.invokeMethod("usageKept", null) }
        }
    }

    private fun recordCommand(revision: Int?) {
        commandRevision = revision ?: commandRevision
    }

    internal fun notifyStopped(failure: StartFailure?, stillCurrent: () -> Boolean) {
        scope.launch(Dispatchers.Main) {
            if (stillCurrent()) {
                channel.invokeMethod(
                    "stopped",
                    mapOf("revision" to commandRevision, "failure" to failure?.code),
                )
            }
        }
    }

    companion object {
        val NAME = "${Components.PACKAGE_NAME}/service"
    }
}
