package com.blue.talk2u

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.sqrt

/** One byte per 20 ms of decoded audio. Timestamped windows preserve silence
 * between packets and stereo centre energy gives vocals more weight than pans. */
internal class MusicEnvelope {
    companion object {
        const val WINDOW_US = 20_000L
        const val MAX_US = 20L * 60 * 1_000_000
    }
    private val power = DoubleArray((MAX_US / WINDOW_US).toInt())
    private val counts = IntArray(power.size)
    private var used = 0

    fun append(pcm: ByteBuffer, timeUs: Long, rate: Int, channels: Int, floating: Boolean) {
        require(rate in 8000..192000 && channels in 1..8)
        val bytes = if (floating) 4 else 2
        val stride = channels * bytes
        val frames = pcm.remaining() / stride
        require(timeUs <= MAX_US && timeUs + frames * 1_000_000L / rate <= MAX_US + 1000)
        val base = pcm.position()
        pcm.order(ByteOrder.nativeOrder())
        fun sample(i: Int) = if (floating) pcm.getFloat(i).toDouble().coerceIn(-1.0, 1.0) else pcm.getShort(i) / 32768.0
        for (frame in 0 until frames step maxOf(1, rate / 12000)) {
            val instant = timeUs + frame * 1_000_000L / rate
            if (instant < 0 || instant >= MAX_US) continue
            val bin = (instant / WINDOW_US).toInt()
            val offset = base + frame * stride
            val value = if (channels == 1) sample(offset) else (sample(offset) + sample(offset + bytes)) * 0.5
            power[bin] += value * value
            counts[bin]++
            used = maxOf(used, bin + 1)
        }
    }

    fun finish(): ByteArray {
        require(used > 0) { "No decoded audio" }
        return ByteArray(used) { i ->
            val rms = sqrt(power[i] / maxOf(1, counts[i]))
            ((rms - .012) * 680).toInt().coerceIn(0, 255).toByte()
        }
    }
}
