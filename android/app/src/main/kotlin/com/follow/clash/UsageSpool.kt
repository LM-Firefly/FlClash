package com.follow.clash

import com.google.gson.JsonParser
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Deferred
import java.io.File

internal interface UsageSource {
    fun take(): String

    fun ack(id: Long)

    fun stop()
}

// The only taker on Android: a step holds [lock] from take to ack, so a reader never sees half of one.
internal class UsageSpool(private val dir: File, private val source: UsageSource) {
    private val lock = Any()
    private var recording = false

    private val switches = ArrayDeque<Switch>()

    // Written holding both locks, by the step that carries a switch out.
    private var enabled = false

    // Called on the main thread in the order the switch commands arrive, so no I/O here.
    // A switch still queued with its answer given has failed with the head: a new one replaces it
    // behind a head that may be running, so no failure is handed out twice and the queue holds two.
    fun accept(on: Boolean): Deferred<Unit> = synchronized(switches) {
        val last = switches.lastOrNull()
        when {
            last != null && last.on == on && !last.done.isCompleted -> last.done
            last == null && on == enabled -> CompletableDeferred(Unit)
            else -> {
                if (switches.size > 1 && last?.done?.isCompleted == true) switches.removeLast()
                Switch(on).also(switches::addLast).done
            }
        }
    }

    fun collect() = synchronized(lock) {
        val opened = carryOut()
        if (enabled && !opened) keepIfRoom()
    }

    fun applySwitches() {
        synchronized(lock) { carryOut() }
    }

    fun endRun() = synchronized(lock) {
        carryOut()
        if (enabled) repeat(LAST_TAKES) { keepLast() }
    }

    // Oldest first.
    fun kept(): List<String> = synchronized(lock) { files().map { it.name } }

    fun read(name: String): String = synchronized(lock) { batchFile(name).readText() }

    fun discard(name: String) = synchronized(lock) {
        val file = batchFile(name)
        check(file.delete() || !file.exists()) { "Unable to drop $name" }
    }

    fun clear() = synchronized(lock) {
        synchronized(switches) {
            if (switches.isEmpty() && enabled) {
                enabled = false
                switches.addLast(Switch(true))
            }
        }
        stop()
        check(dir.deleteRecursively()) { "Unable to clear $dir" }
    }

    // A switch queued behind one that failed fails with it, so no one waits on it for a later step.
    private fun carryOut(): Boolean {
        var opened = false
        while (true) {
            val next = synchronized(switches) { switches.firstOrNull() } ?: return opened
            try {
                if (next.on) keepIfRoom() else close()
            } catch (error: Throwable) {
                synchronized(switches) { switches.toList() }.forEach { it.done.completeExceptionally(error) }
                throw error
            }
            opened = next.on
            synchronized(switches) {
                switches.removeFirst()
                enabled = next.on
            }
            next.done.complete(Unit)
        }
    }

    private fun close() {
        if (!recording) return
        try {
            repeat(LAST_TAKES) { keepLast() }
        } finally {
            stop()
        }
    }

    private fun stop() {
        source.stop()
        recording = false
    }

    private fun keepIfRoom() {
        val (id, batch) = take() ?: return
        if (files().size < LIMIT) keep(id, batch)
    }

    private fun keepLast() {
        val (id, batch) = take() ?: return
        keep(id, batch)
    }

    private fun take(): Pair<Long, String>? {
        recording = true
        val batch = source.take()
        val id = JsonParser.parseString(batch).asJsonObject.get("id").asLong
        return if (id == 0L) null else id to batch
    }

    private fun keep(id: Long, batch: String) {
        write(File(dir, "$id.json"), batch)
        source.ack(id)
    }

    private fun write(file: File, batch: String) {
        check(dir.isDirectory || dir.mkdirs()) { "Unable to create $dir" }
        val temporary = File(dir, TEMPORARY)
        temporary.writeText(batch)
        check(temporary.renameTo(file)) { "Unable to keep ${file.name}" }
    }

    private fun batchFile(name: String): File {
        require(NAME.matches(name)) { "Not a kept batch: $name" }
        return File(dir, name)
    }

    private fun files(): List<File> {
        if (!dir.exists()) return emptyList()
        val kept = checkNotNull(dir.listFiles { _, name -> NAME.matches(name) }) { "Unable to list $dir" }
        return kept.sortedBy { it.name.removeSuffix(".json").toLong() }
    }

    private class Switch(val on: Boolean) {
        val done = CompletableDeferred<Unit>()
    }

    private companion object {
        const val LIMIT = 2000
        const val LAST_TAKES = 2
        const val TEMPORARY = "kept.tmp"
        val NAME = Regex("""[0-9]{1,18}\.json""")
    }
}
