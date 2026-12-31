package com.follow.clash

import android.content.Intent
import android.os.PowerManager
import com.follow.clash.common.BroadcastAction
import com.follow.clash.common.GlobalState
import com.follow.clash.common.receiveBroadcastFlow
import com.follow.clash.common.runIdOf
import com.follow.clash.core.CoreCallException
import com.follow.clash.models.HostRun
import com.follow.clash.models.SharedState
import com.follow.clash.plugins.VpnConsentPlugin
import com.follow.clash.service.NetworkObserver
import com.follow.clash.service.ServiceConfig
import com.follow.clash.service.models.NotificationParams
import com.follow.clash.system.SystemPlugin
import io.flutter.embedding.engine.FlutterEngine
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeoutOrNull

private const val NETWORK_WAIT_MILLIS = 1_000L

/** Passes what the user and the system ask for on to the host, which alone decides whether the run is on. */
object ServiceState {
    private val system = AndroidServiceSystem(
        permissions = { engine?.plugin<SystemPlugin>() },
        vpnConsent = { engine?.plugin<VpnConsentPlugin>() },
    )
    private val ground = ServiceGround(
        system,
        { session, params -> HostLink.tell("ground.tell", params, session) },
        GlobalState::log,
    )
    private val work =
        SystemWork(AndroidUpdateSystem(GlobalState.application), GlobalState, HostLink::tell, GlobalState::log)

    // Opening the host blocks, and what the user asked for last is to come last.
    @OptIn(ExperimentalCoroutinesApi::class)
    private val inOrder = Dispatchers.IO.limitedParallelism(1)

    private val app = MutableStateFlow<FlutterEngine?>(null)
    private val engine get() = app.value

    private val shared = HostLink.state.map { it.look }.distinctUntilChanged().map(::sharedOr)

    internal val tile = HostLink.state.map { it.run.tileLook }.combine(shared, ::Pair).distinctUntilChanged()

    init {
        GlobalState.launch { ground.follow(HostLink.state.map { it.session to it.ground }.distinctUntilChanged()) }
        // Before any connect: the first list of a new process has what the last one left removed.
        GlobalState.launch { work.follow(HostLink.state.mapNotNull { it.work }.distinctUntilChanged()) }
        GlobalState.launch { HostLink.state.mapNotNull { it.startsAtBoot }.distinctUntilChanged().collect(::startAtBoot) }
        GlobalState.launch { followScreen() }
        GlobalState.launch { tellNetworks() }
        GlobalState.launch {
            val runs = HostLink.state.map { it.run }.distinctUntilChanged()
            shared.combine(runs, ::Pair).collect { (state, run) -> show(state, run) }
        }
        GlobalState.launch {
            var shown = 0L
            HostLink.state.map { it.notices }.distinctUntilChanged().collect { notices ->
                val news = notices.lastOrNull { it.id > shown }
                shown = notices.lastOrNull()?.id ?: 0
                if (engine == null) GlobalState.application.showToast(news?.text)
            }
        }
    }

    /** Tells each run anew, as the host may be another one. */
    private suspend fun followScreen() {
        val runs = HostLink.state.map { state -> state.session.takeIf { state.run.ready } }.distinctUntilChanged()
        runs.collectLatest { run ->
            if (run == null) return@collectLatest
            val power = GlobalState.application.getSystemService(PowerManager::class.java)
            GlobalState.application.receiveBroadcastFlow(first = Intent()) {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
            }
                .map { power?.isInteractive ?: true }
                .distinctUntilChanged()
                .collect { HostLink.tell("ground.screen", mapOf("on" to it)) }
        }
    }

    /** Tells each host anew, once it has said something, as what it is told before is dropped. */
    private suspend fun tellNetworks() {
        val reads = HostLink.state.map { it.isOnDemand && !BuildConfig.DEVELOPER }
        val networks = runNetworks(currentNetworks, reads, WifiNames::of)
        val hosts = HostLink.state.map { state -> state.session.takeIf { state.rev > 0 } }.distinctUntilChanged()
        hosts.collectLatest { host ->
            if (host == null) return@collectLatest
            coroutineScope {
                launch(start = CoroutineStart.UNDISPATCHED) {
                    ServiceConfig.alwaysOn.collect { HostLink.tell("ground.always_on", mapOf("on" to it)) }
                }
                launch {
                    app.map { it != null }.distinctUntilChanged().collectLatest { isShown ->
                        if (isShown) defaultNetworks.collect { HostLink.tell("run.default_network", it) }
                    }
                }
                networks.collect { HostLink.tell("run.network", it.params) }
            }
        }
    }

    /** A run on demand started before that would carry traffic by the rules until it is paused. */
    private suspend fun networkTold() = withTimeoutOrNull(NETWORK_WAIT_MILLIS) {
        HostLink.state.first { it.rev > 0 && (!it.isOnDemand || it.run.network != null) }
    }

    fun connect() {
        NetworkObserver.start()
        HostLink.connect()
    }

    fun attachFlutterEngine(next: FlutterEngine) {
        app.value = next
    }

    fun detachFlutterEngine(last: FlutterEngine) {
        if (!app.compareAndSet(last, null)) return
        GlobalState.launch(inOrder) { HostLink.tell("ui.gone") }
    }

    fun handleToggleAction() = act("run.toggle")

    fun handleStartAction() = act("run.start")

    fun handleStopAction() = act("run.stop")

    fun handleResumeAction() = GlobalState.async(inOrder) {
        try {
            HostLink.ask("run.resume", mapOf("on" to true))
        } catch (error: CoreCallException) {
            GlobalState.log("run.resume: ${error.message}")
            GlobalState.application.showToast(error.message)
        }
    }

    fun handleBootCompleted() = act("run.start", quiet = true)

    fun handleBroadcast(action: BroadcastAction, extra: (String) -> Long?): Deferred<Unit>? = when (action) {
        BroadcastAction.VPN_START_REQUESTED -> handleStartAction()
        BroadcastAction.VPN_REVOKED -> {
            if (runIdOf(extra)?.let(ground::revoked) == true) showTip { stopTip }
            null
        }
    }

    private fun act(method: String, quiet: Boolean = false): Deferred<Unit> = GlobalState.async(inOrder) {
        var runs = false
        try {
            connect()
            val isRunning = HostLink.state.value.run.running
            if (isRunning) {
                if (method != "run.start") showTip { stopTip }
            } else if (method != "run.stop") {
                showTip { startTip }
                // Suspended, it would let a stop that comes after it go first.
                runBlocking { networkTold() }
            }
            val start = if (method == "run.stop") emptyMap() else HostLink.alone() + ("quiet" to quiet)
            runs = HostLink.ask(method, start)
        } catch (error: CoreCallException) {
            GlobalState.log("$method: ${error.message}")
            if (!quiet) GlobalState.application.showToast(error.message)
        } finally {
            // The system may have started one for a run that came to nothing before it was set up.
            if (!runs) system.stopServices()
        }
    }

    private fun showTip(tip: SharedState.() -> String?) =
        GlobalState.application.showToast(sharedOr(HostLink.state.value.look).tip())

    /** What the host says, or what was kept where none has been there yet. */
    private fun sharedOr(look: SharedState?) = look ?: GlobalState.application.storedState.shared

    private fun show(state: SharedState, run: HostRun) {
        ServiceConfig.updateNotificationParams(
            NotificationParams(
                title = state.currentProfileName,
                stopText = state.stopText,
                onlyStatisticsProxy = state.onlyStatisticsProxy,
                showStopAction = state.showStopAction,
                pause = state.pauseNotice(run),
            ),
        )
        ServiceConfig.updateMitm(state.mitm)
    }
}
