package com.blue.talk2u

import java.util.concurrent.TimeUnit
import java.util.concurrent.locks.ReentrantReadWriteLock
import kotlin.concurrent.read

/** Camera classification is optional while a conversation needs the accelerator. */
internal class CompanionInferenceGate {
    private val lock = ReentrantReadWriteLock(true)

    fun <T> foreground(infer: () -> T): T = lock.read(infer)

    fun <T : Any> tryClassify(infer: () -> T): T? {
        val exclusive = lock.writeLock()
        if (!exclusive.tryLock(0, TimeUnit.MILLISECONDS)) return null
        return try {
            infer()
        } finally {
            exclusive.unlock()
        }
    }
}
