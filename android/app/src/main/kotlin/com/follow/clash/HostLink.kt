package com.follow.clash

import android.app.Application
import android.content.Context.MODE_PRIVATE
import android.content.pm.ApplicationInfo
import android.os.Build
import android.os.Environment
import com.follow.clash.common.GlobalState
import com.follow.clash.core.CoreCallException
import com.follow.clash.core.CoreClient
import com.follow.clash.core.HostTransport
import com.follow.clash.models.Asked
import com.follow.clash.models.HostNotice
import com.follow.clash.models.HostRun
import com.follow.clash.models.SharedState
import com.follow.clash.models.Wanted
import com.follow.clash.system.SystemCaStore
import com.follow.clash.system.deviceNames
import com.google.gson.Gson
import com.google.gson.JsonElement
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.suspendCancellableCoroutine
import java.io.File
import java.util.Locale
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

internal data class HostState(
    /** Another number is another host, which counts its [rev] anew. */
    val session: Int = 0,
    val rev: Long = 0,
    val run: HostRun = HostRun(),
    val ground: Asked? = null,
    /** The rules are followed, and only then is the name of a Wi-Fi of use. */
    val isOnDemand: Boolean = false,
    val notices: List<HostNotice> = emptyList(),
    /** None until this host has said what it wants, which may be nothing. */
    val work: List<Wanted>? = null,
    val startsAtBoot: Boolean? = null,
    val look: SharedState? = null,
)

internal object HostLink {
    private val gson = Gson()
    private val client = CoreClient(
        HostTransport { gson.toJson(given()) },
        log = GlobalState::log,
        peer = "host",
        reopens = false,
    )
    private val mutableState = MutableStateFlow(HostState())
    val state = mutableState.asStateFlow()
    /** Where earlier versions kept usage, which the host takes in as it starts. */
    val keptUsage get() = File(GlobalState.application.noBackupFilesDir, "usage-spool")

    /** The system's download manager can write to no directory inside the app's own. */
    val updates get() = GlobalState.application.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)?.let { File(it, "update") }

    @Volatile
    private var isOpen = false

    @Synchronized
    fun connect() {
        if (isOpen) return
        client.open()
        isOpen = true
        client.watch("state.watch", emptyMap(), onLost = ::lost, onSnapshot = ::take, onEvent = ::take)
    }

    /** Before the app erases what the host has open; the next [connect] opens another. */
    fun leave() = client.close()

    // Takes no lock: [connect] may hold it while it waits for the thread this comes on.
    private fun lost() {
        mutableState.update { HostState(session = it.session + 1) }
        isOpen = false
    }

    private fun take(change: JsonElement) {
        val topics = change.asJsonObject.getAsJsonObject("topics")
        mutableState.update { state ->
            state.copy(
                rev = change.asJsonObject["rev"].asLong,
                run = topics["run"]?.let { gson.fromJson(it, HostRun::class.java) } ?: state.run,
                ground = topics["ground"]?.let { gson.fromJson(it, Asked::class.java) } ?: state.ground,
                isOnDemand = topics["on_demand"]?.let { !it.isJsonNull } ?: state.isOnDemand,
                notices = topics["notices"]?.asJsonArray?.map { gson.fromJson(it, HostNotice::class.java) } ?: state.notices,
                work = topics["system_work"]?.asJsonArray?.map { gson.fromJson(it, Wanted::class.java) } ?: state.work,
                startsAtBoot = topics["starts_at_boot"]?.asBoolean ?: state.startsAtBoot,
                look = topics["service_look"]?.let { gson.fromJson(it, SharedState::class.java) } ?: state.look,
            )
        }
    }

    /** Only [connect] opens the next host. With a [session], only for the host of that one. */
    @Synchronized
    fun tell(method: String, params: Map<String, Any?> = emptyMap(), session: Int? = null) {
        if (isOpen && (session == null || session == state.value.session)) client.send(method, params)
    }

    /** Answers whether it runs, once the run is as [method] has it or has failed to be. */
    suspend fun ask(method: String, params: Map<String, Any?> = emptyMap()): Boolean {
        val session = state.value.session
        if (!isOpen) throw lostError()
        val answer = suspendCancellableCoroutine { continuation ->
            client.callAsync(method, params).whenComplete { answer, error ->
                if (error == null) continuation.resume(answer) else continuation.resumeWithException(error)
            }
        }
        val rev = answer?.asJsonObject?.get("rev")?.asLong ?: 0
        val settled = state.first { it.session != session || it.rev >= rev && it.run.isSettled }
        if (settled.session != session) throw lostError()
        return settled.run.running
    }

    private fun lostError() = CoreCallException("unavailable", "the session was lost")

    private fun given(): Map<String, Any?> {
        val application = GlobalState.application
        val info = application.packageManager.getPackageInfo(application.packageName, 0)
        val preferences = runCatching { application.getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).all }.getOrNull()
        return mapOf(
            "home" to application.filesDir.path,
            "cache" to application.cacheDir.path,
            "build" to info.versionName,
            // Left out where it cannot be read, which the host tells from a new install.
            "former" to preferences?.let { kept -> HOSTED.associateWith { kept["flutter.$it"] }.filterValues { it != null } },
            // `Device` in `services/host/src/host.rs`.
            "device" to mapOf(
                "os" to "android",
                "developer_build" to BuildConfig.DEVELOPER,
                "debug" to (application.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0),
                "user_agent" to "FlClash/v${info.versionName} clash-verge Platform/android",
                "device_names" to deviceNames(application),
                "language" to Locale.getDefault().toLanguageTag(),
                "system_version" to "",
                "sdk_int" to Build.VERSION.SDK_INT,
                "own_app" to application.packageName,
                "kept_usage" to keptUsage.path,
                "updates" to updates?.path,
                "roots" to bundledRoots(application),
            ),
        )
    }

    /** The bundle the Core embeds, which only the CI of a release fills. */
    private fun bundledRoots(application: Application): String =
        application.assets.open("flutter_assets/concord/assets/ca-certificates.crt").bufferedReader().use { it.readText() }

    fun alone(): Map<String, Any?> = mapOf(
        "trusted_ca" to trustedCa(File(GlobalState.application.filesDir, "mitm/ca.crt")),
        "legacy" to GlobalState.application.storedState.legacySetup,
    )

    /** Empty once the user has removed it from the device; the Core takes null as nothing said. */
    private fun trustedCa(file: File): String? {
        if (!file.exists()) return null
        return runCatching { SystemCaStore.trustedFingerprint(file.readBytes()) }.getOrNull().orEmpty()
    }

    private val HOSTED = listOf("config", "clash_config", "host_credential", "version", "upgradeVersion")
}
