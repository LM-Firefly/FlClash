package com.follow.clash.system

import android.Manifest.permission.ACCESS_BACKGROUND_LOCATION
import android.Manifest.permission.ACCESS_COARSE_LOCATION
import android.Manifest.permission.ACCESS_FINE_LOCATION
import org.junit.Assert.assertEquals
import org.junit.Test

class WifiNameAccessTest {
    private val foreground = listOf(ACCESS_FINE_LOCATION, ACCESS_COARSE_LOCATION)

    private val background = listOf(ACCESS_BACKGROUND_LOCATION)

    @Test
    fun `Android 9 and earlier take no background permission`() {
        assertEquals(foreground, nextLocationQuestion(28, foreground = false, background = false))
        assertEquals(null, nextLocationQuestion(28, foreground = true, background = false))
    }

    @Test
    fun `Android 10 asks for both at once`() {
        assertEquals(foreground + background, nextLocationQuestion(29, foreground = false, background = false))
        assertEquals(background, nextLocationQuestion(29, foreground = true, background = false))
        assertEquals(null, nextLocationQuestion(29, foreground = true, background = true))
    }

    @Test
    fun `Android 11 and later ask for the background on its own`() {
        for (sdk in listOf(30, 36)) {
            assertEquals(foreground, nextLocationQuestion(sdk, foreground = false, background = false))
            assertEquals(background, nextLocationQuestion(sdk, foreground = true, background = false))
            assertEquals(null, nextLocationQuestion(sdk, foreground = true, background = true))
        }
    }

    @Test
    fun `a refusal is for good once Android stops wanting a rationale`() {
        for (before in listOf(false, true)) for (after in listOf(false, true)) for (earlier in listOf(false, true)) {
            val expected = when {
                after -> false
                before -> true
                else -> earlier
            }
            assertEquals("$before $after $earlier", expected, isRefusedForGood(before, after, earlier))
        }
    }

    @Test
    fun `the battery saver's list names the app whole`() {
        assertEquals(true, isListed("com.a, com.follow.clash ,com.b", "com.follow.clash"))
        assertEquals(false, isListed("com.follow.clash.dev", "com.follow.clash"))
        assertEquals(false, isListed(null, "com.follow.clash"))
    }
}
