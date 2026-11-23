package com.blue.talk2u

import android.content.ComponentCallbacks2
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MemoryTrimPolicyTest {
    @Test
    fun `switching apps does not cancel speech or unload models`() {
        assertFalse(MemoryTrimPolicy.shouldTrimCaches(ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN))
        assertFalse(MemoryTrimPolicy.shouldReleaseModels(ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN))
    }

    @Test
    fun `moderate running pressure only releases caches`() {
        assertTrue(MemoryTrimPolicy.shouldTrimCaches(ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW))
        assertFalse(MemoryTrimPolicy.shouldReleaseModels(ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW))
        assertFalse(MemoryTrimPolicy.shouldTrimCaches(ComponentCallbacks2.TRIM_MEMORY_RUNNING_MODERATE))
    }

    @Test
    fun `critical and background pressure still release models`() {
        for (level in listOf(
            ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL,
            ComponentCallbacks2.TRIM_MEMORY_BACKGROUND,
            ComponentCallbacks2.TRIM_MEMORY_MODERATE,
            ComponentCallbacks2.TRIM_MEMORY_COMPLETE,
        )) {
            assertTrue(MemoryTrimPolicy.shouldTrimCaches(level))
            assertTrue(MemoryTrimPolicy.shouldReleaseModels(level))
        }
    }
}
