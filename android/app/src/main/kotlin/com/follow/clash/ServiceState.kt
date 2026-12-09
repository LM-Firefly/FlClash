package com.follow.clash

import com.follow.clash.common.BroadcastAction
import io.flutter.embedding.engine.FlutterEngine

object ServiceState {
    internal val machine = ServiceStateMachine(AndroidServiceStateHost)

    val runState = machine.runState

    val isRunRequested: Boolean
        get() = machine.isRunRequested

    fun attachFlutterEngine(engine: FlutterEngine) =
        AndroidServiceStateHost.attachFlutterEngine(engine)

    fun detachFlutterEngine(engine: FlutterEngine) =
        AndroidServiceStateHost.detachFlutterEngine(engine)

    suspend fun handleToggleAction() = machine.handleToggleAction()

    suspend fun handleStartAction() = machine.handleStartAction()

    suspend fun handleStopAction() = machine.handleStopAction()

    suspend fun handleBroadcast(action: BroadcastAction, extra: (String) -> Long?) =
        machine.handleBroadcast(action, extra)
}
