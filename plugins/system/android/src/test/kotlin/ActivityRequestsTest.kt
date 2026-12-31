package com.follow.clash.system

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import com.follow.clash.common.RequestCodes
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Proxy

@OptIn(ExperimentalCoroutinesApi::class)
class ActivityRequestsTest {
    private val shown = mutableListOf<Int>()

    private val requests = ActivityRequests { _, _, code -> shown += code }

    private val granted = Outcome.Answered(setOf(NAME))

    private fun attach(requests: ActivityRequests = this.requests) {
        val activity = Activity()
        val binding = Proxy.newProxyInstance(
            javaClass.classLoader,
            arrayOf(ActivityPluginBinding::class.java),
        ) { _, method, _ -> if (method.name == "getActivity") activity else null }
        requests.attach(binding as ActivityPluginBinding)
    }

    private fun answer(granted: Boolean) = requests.onRequestPermissionsResult(
        CODE,
        arrayOf(NAME),
        intArrayOf(if (granted) PackageManager.PERMISSION_GRANTED else PackageManager.PERMISSION_DENIED),
    )

    @Test
    fun `nothing is asked without an activity`() = runTest {
        assertEquals(Outcome.NoActivity, requests.ask(CODE, listOf(NAME)))
        assertTrue(shown.isEmpty())
    }

    @Test
    fun `a question the system refuses to show is withdrawn`() = runTest {
        var refuse = true
        val requests = ActivityRequests { _, _, _ -> if (refuse) error("refused") }
        attach(requests)
        assertEquals(Outcome.NoActivity, requests.ask(CODE, listOf(NAME)))

        refuse = false
        val next = async(UnconfinedTestDispatcher(testScheduler)) { requests.ask(CODE, listOf(NAME)) }
        assertFalse(next.isCompleted)
        requests.abandon()
        assertEquals(Outcome.Abandoned, next.await())
    }

    @Test
    fun `two askers of one question get the same answer`() = runTest(UnconfinedTestDispatcher()) {
        attach()
        val first = async { requests.ask(CODE, listOf(NAME)) }
        val second = async { requests.ask(CODE, listOf(NAME)) }
        assertEquals(listOf(CODE), shown)

        answer(granted = true)

        assertEquals(granted, first.await())
        assertEquals(granted, second.await())
    }

    @Test
    fun `a question outlives a rotation and an asker that gave up`() = runTest(UnconfinedTestDispatcher()) {
        attach()
        var answered = 0
        val first = async { requests.ask(CODE, listOf(NAME)) { answered++ } }
        first.cancel()
        requests.detach()
        attach()
        val second = async { requests.ask(CODE, listOf(NAME)) }

        answer(granted = true)

        assertEquals(granted, second.await())
        assertEquals(listOf(CODE), shown)
        assertEquals(1, answered)
    }

    @Test
    fun `a question ends with its activity, and a late answer goes nowhere`() = runTest(UnconfinedTestDispatcher()) {
        attach()
        var answered = 0
        val asked = async { requests.ask(CODE, listOf(NAME)) { answered++ } }

        requests.abandon()
        assertEquals(Outcome.Abandoned, asked.await())

        assertTrue(answer(granted = true))
        assertEquals(0, answered)
    }

    @Test
    fun `a question the system drops was not answered, and another plugin's is left alone`() = runTest(
        UnconfinedTestDispatcher(),
    ) {
        attach()
        var answered = 0
        val asked = async { requests.ask(CODE, listOf(NAME)) { answered++ } }
        assertFalse(requests.onRequestPermissionsResult(RequestCodes.SYSTEM.last + 1, arrayOf(), intArrayOf()))

        requests.onRequestPermissionsResult(CODE, arrayOf(), intArrayOf())

        assertEquals(Outcome.NoActivity, asked.await())
        assertEquals(0, answered)
    }

    @Test
    fun `a page is waited for until the user or its activity leaves it`() = runTest(UnconfinedTestDispatcher()) {
        attach()
        val left = async { requests.visit(CODE, listOf(Intent())) }
        assertFalse(left.isCompleted)
        assertTrue(requests.onActivityResult(CODE, 0, null))
        assertTrue(left.isCompleted)

        val abandoned = async { requests.visit(CODE, listOf(Intent())) }
        requests.abandon()
        assertTrue(abandoned.isCompleted)

        val none = async { requests.visit(CODE, emptyList()) }
        assertTrue(none.isCompleted)
    }

    private companion object {
        const val NAME = "permission"
        val CODE = RequestCodes.SYSTEM.first
    }
}
