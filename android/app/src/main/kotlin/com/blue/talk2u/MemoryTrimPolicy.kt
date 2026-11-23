package com.blue.talk2u

import android.content.ComponentCallbacks2

/** UI_HIDDEN is a visibility signal, not a memory-pressure severity. */
internal object MemoryTrimPolicy {
    fun shouldTrimCaches(level: Int): Boolean =
        level != ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN &&
            level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW

    fun shouldReleaseModels(level: Int): Boolean =
        level != ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN &&
            level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL
}
