package com.follow.clash

import com.follow.clash.models.SystemDownload
import com.follow.clash.models.Wanted
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.launch
import java.io.File

internal enum class Outcome(val wire: String) {
    OK("ok"),
    FAILED("failed"),
    NEEDS_PERMISSION("needs_permission"),
    NO_WINDOW("no_window"),
    ABORTED("aborted"),
}

internal data class Finished(val result: Outcome, val reason: Int? = null, val message: String = "")

internal interface UpdateSystem {
    /** What it downloaded stays until [keepOnly] leaves out its [id], also where this is cancelled. */
    suspend fun download(id: String, work: SystemDownload, moved: (received: Long, total: Long?) -> Unit): Finished

    fun keepOnly(ids: Set<String>)

    suspend fun install(apk: File): Finished
}

/** Does what `services/host/src/engine/system_work.rs` lists, and nothing that is no longer in it. */
internal class SystemWork(
    private val system: UpdateSystem,
    private val scope: CoroutineScope,
    private val tell: (method: String, params: Map<String, Any?>) -> Unit,
    private val log: (String) -> Unit,
) {
    private class Held(val download: SystemDownload?, val job: Job)

    private val held = mutableMapOf<String, Held>()

    /** What is under way goes on while no host says what it wants, so that is not to be taken for an empty list. */
    suspend fun follow(lists: Flow<List<Wanted>>) = lists.collect(::align)

    private suspend fun align(list: List<Wanted>) {
        for (id in held.keys - list.mapTo(mutableSetOf()) { it.id }) {
            held.remove(id)?.job?.cancelAndJoin()
        }
        runCatching { system.keepOnly(held.filterValues { it.download != null }.keys) }
            .onFailure { log("Unable to remove downloads: $it") }
        for (wanted in list) {
            if (wanted.id in held) continue
            val apk = held[wanted.install]?.download?.let { File(it.path) }
            held[wanted.id] = Held(wanted.download, scope.launch { run(wanted, apk) })
        }
    }

    private suspend fun run(wanted: Wanted, apk: File?) {
        val (result, reason, message) = try {
            when {
                wanted.download != null -> system.download(wanted.id, wanted.download) { received, total ->
                    tell("system_work.progress", mapOf("id" to wanted.id, "received" to received, "total" to total))
                }
                apk != null -> system.install(apk)
                else -> Finished(Outcome.FAILED, message = "not known here")
            }
        } catch (error: Exception) {
            currentCoroutineContext().ensureActive()
            Finished(Outcome.FAILED, message = error.toString())
        }
        tell(
            "system_work.done",
            mapOf("id" to wanted.id, "result" to result.wire, "reason" to reason, "message" to message),
        )
    }
}
