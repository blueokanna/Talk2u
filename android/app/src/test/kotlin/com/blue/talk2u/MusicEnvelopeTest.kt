package com.blue.talk2u

import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.*
import org.junit.Test

class MusicEnvelopeTest {
    @Test fun packetsPreserveStereoCentreAndTimestampedSilence() {
        val envelope = MusicEnvelope()
        fun append(time: Long, left: Short, right: Short) {
            val packet = ByteBuffer.allocate(8 + 160 * 4).order(ByteOrder.nativeOrder())
            packet.position(8)
            repeat(160) { packet.putShort(left); packet.putShort(right) }
            packet.flip(); packet.position(8)
            envelope.append(packet, time, 8000, 2, false)
        }
        append(0L, 8192, 8192)
        append(40_000L, 8192, -8192)
        val levels = envelope.finish().map { it.toInt() and 255 }
        assertEquals(3, levels.size)
        assertTrue(levels[0] in 155..165)
        assertEquals(listOf(0, 0), levels.drop(1))
    }

    @Test fun floatingMonoAndLongRecordingsAreBounded() {
        val buffer = ByteBuffer.allocate(160 * 4).order(ByteOrder.nativeOrder())
        repeat(160) { buffer.putFloat(1f) }
        buffer.flip()
        val envelope = MusicEnvelope()
        envelope.append(buffer, 0, 8000, 1, true)
        assertEquals(255, envelope.finish().single().toInt() and 255)
        assertThrows(IllegalArgumentException::class.java) {
            envelope.append(buffer, MusicEnvelope.MAX_US, 8000, 1, true)
        }
    }
}
