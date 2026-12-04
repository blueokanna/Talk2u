package com.blue.talk2u

import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CompanionInferenceGateTest {
    @Test
    fun foregroundWorkCanOverlapWhileClassificationSkipsBusyPeriods() {
        val gate = CompanionInferenceGate()
        val workers = Executors.newFixedThreadPool(2)
        val running = CountDownLatch(2)
        val release = CountDownLatch(1)
        try {
            val jobs = List(2) {
                workers.submit<Boolean> {
                    gate.foreground {
                        running.countDown()
                        release.await(5, TimeUnit.SECONDS)
                    }
                }
            }
            assertTrue(running.await(5, TimeUnit.SECONDS))
            assertNull(gate.tryClassify { error("Classification should skip a busy accelerator") })
            release.countDown()
            jobs.forEach { assertTrue(it.get(5, TimeUnit.SECONDS)) }
            assertEquals("classified", gate.tryClassify { "classified" })
        } finally {
            release.countDown()
            workers.shutdownNow()
        }
    }
}
