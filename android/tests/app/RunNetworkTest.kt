package com.follow.clash

import com.follow.clash.service.NetworkKind
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class RunNetworkTest {
    @Test
    fun `the name of a Wi-Fi is read only while the run is on demand`() = runTest {
        val current = MutableStateFlow<CurrentNetwork?>(CurrentNetwork(1, NetworkKind.WIFI))
        val readsNames = MutableStateFlow(false)
        val read = mutableListOf<Long>()
        val told = mutableListOf<RunNetwork>()
        val networks = runNetworks(current, readsNames) { handle ->
            read += handle
            flowOf("Home")
        }
        backgroundScope.launch { networks.toList(told) }

        testScheduler.runCurrent()
        assertEquals(emptyList<Long>(), read)
        assertEquals(listOf(RunNetwork(NetworkKind.WIFI)), told)

        readsNames.value = true
        testScheduler.runCurrent()
        current.value = CurrentNetwork(2, NetworkKind.CELLULAR)
        testScheduler.runCurrent()
        current.value = null
        testScheduler.runCurrent()
        assertEquals(listOf(1L), read)
        val expected = listOf(
            RunNetwork(NetworkKind.WIFI),
            RunNetwork(NetworkKind.WIFI, "Home"),
            RunNetwork(NetworkKind.CELLULAR),
            RunNetwork(null),
        )
        assertEquals(expected, told)
    }

    @Test
    fun `a name the system withholds is none`() {
        assertEquals("Home", ssidOf("\"Home\""))
        assertNull(ssidOf("<unknown ssid>"))
        assertNull(ssidOf(null))
    }
}
