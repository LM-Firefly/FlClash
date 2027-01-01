package com.follow.clash.service

import com.follow.clash.service.modules.onIdleMode
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class IdleModeModuleTest {
    @Test
    fun `each entry into idle closes once and leaving it does not`() =
        runTest {
            var closed = 0

            backgroundScope.onIdleMode(true) { closed++ }
            backgroundScope.onIdleMode(false) { closed++ }
            assertEquals("the broadcast does not wait for the Core", 0, closed)
            runCurrent()
            assertEquals("awake again before the close ran", 1, closed)

            backgroundScope.onIdleMode(true) { closed++ }
            runCurrent()
            assertEquals(2, closed)
        }
}
