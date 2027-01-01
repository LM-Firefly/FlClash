package com.follow.clash

import com.follow.clash.models.SystemDownload
import com.follow.clash.models.Wanted
import com.google.gson.Gson
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

private class FakeUpdates : UpdateSystem {
    val done = mutableListOf<String>()
    var downloaded = CompletableDeferred<Finished>()
    var installed = CompletableDeferred<Finished>()

    override suspend fun download(
        id: String,
        work: SystemDownload,
        moved: (received: Long, total: Long?) -> Unit,
    ): Finished {
        done += "download $id ${work.path}"
        moved(5, null)
        try {
            return downloaded.await()
        } finally {
            done += "leave $id"
        }
    }

    override fun keepOnly(ids: Set<String>) {
        done += "keep $ids"
    }

    override suspend fun install(apk: File): Finished {
        done += "install $apk"
        return installed.await()
    }
}

@OptIn(ExperimentalCoroutinesApi::class)
class SystemWorkTest {
    private val system = FakeUpdates()
    private val told = mutableListOf<String>()
    private val lists = Channel<List<Wanted>>(Channel.UNLIMITED)

    private fun TestScope.follows() {
        val work = SystemWork(
            system,
            backgroundScope,
            tell = { method, params -> told += "$method ${params.values.joinToString(" ")}" },
            log = {},
        )
        backgroundScope.launch { work.follow(lists.receiveAsFlow()) }
    }

    private fun TestScope.lists(vararg wanted: Wanted) {
        lists.trySend(wanted.toList())
        testScheduler.runCurrent()
    }

    private fun seen() = system.done.toList().also { system.done.clear() }

    private fun said() = told.toList().also { told.clear() }

    private val apk = Wanted("a", download = SystemDownload("url", "/apk", "agent"))
    private val install = Wanted("b", install = "a")

    @Test
    fun `a download is begun once and tells how it goes`() = runTest {
        follows()
        lists(apk)
        lists(apk)
        assertEquals(listOf("keep []", "download a /apk", "keep [a]"), seen())
        assertEquals(listOf("system_work.progress a 5 null"), said())

        system.downloaded.complete(Finished(Outcome.FAILED, 404, "gone"))
        testScheduler.runCurrent()
        assertEquals(listOf("system_work.done a failed 404 gone"), said())
        lists(apk)
        assertEquals(emptyList<String>(), said())
    }

    @Test
    fun `what is no longer listed is stopped before its file goes, and says nothing`() = runTest {
        follows()
        lists(apk)
        seen() + said()
        lists()
        assertEquals(listOf("leave a", "keep []"), seen())
        assertEquals(emptyList<String>(), said())
    }

    @Test
    fun `what another process left is cleared by the first list`() = runTest {
        follows()
        lists()
        assertEquals(listOf("keep []"), seen())
    }

    @Test
    fun `only the file of a listed download is installed`() = runTest {
        follows()
        system.downloaded.complete(Finished(Outcome.OK))
        lists(apk)
        seen() + said()
        lists(apk, install)
        assertEquals(listOf("keep [a]", "install /apk"), seen())
        system.installed.complete(Finished(Outcome.NEEDS_PERMISSION))
        testScheduler.runCurrent()
        assertEquals(listOf("system_work.done b needs_permission null "), said())

        lists(apk, Wanted("c", install = "another"))
        assertEquals(listOf("keep [a]"), seen())
        assertEquals(listOf("system_work.done c failed null not known here"), said())
    }

    @Test
    fun `an install that throws has failed`() = runTest {
        follows()
        system.downloaded.complete(Finished(Outcome.OK))
        system.installed.completeExceptionally(IllegalStateException("no session"))
        lists(apk, install)
        assertEquals("system_work.done b failed null java.lang.IllegalStateException: no session", said().last())
    }

    @Test
    fun `the host and this name the same`() {
        val sample = JsonParser.parseString(File("../../services/host/tests/wire/app_update.json").readText())
        val shared: JsonObject = sample.asJsonObject
        val work = shared["work"].asJsonArray.map { Gson().fromJson(it, Wanted::class.java) }
        val download = SystemDownload("https://example.com/FlClash.apk", "/update/a-1/FlClash.apk", "Mozilla/5.0")
        assertEquals(listOf(Wanted("a-1", download), Wanted("a-2", install = "a-1")), work)
        assertEquals(shared["results"].asJsonArray.map { it.asString }, Outcome.entries.map { it.wire })
    }
}
