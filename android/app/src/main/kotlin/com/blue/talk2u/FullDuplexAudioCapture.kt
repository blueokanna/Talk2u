package com.blue.talk2u

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.AutomaticGainControl
import android.media.audiofx.NoiseSuppressor
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.util.Log
import io.flutter.plugin.common.EventChannel
import java.io.Closeable
import java.util.concurrent.Semaphore

/**
 * Capture path built for simultaneous playback and recording.
 *
 * The `record` plugin opens a generic microphone source and never attaches an
 * echo canceller, so anything the speaker emits is fed straight back into the
 * recognizer. This engine uses [MediaRecorder.AudioSource.VOICE_COMMUNICATION],
 * the source Android tunes for call routing, and attaches the platform's
 * hardware [AcousticEchoCanceler] to the real audio session id. Whether the
 * canceller exists, and whether it actually reported `enabled`, is measured
 * rather than assumed; callers use that to decide if full-duplex barge-in is
 * safe.
 */
class FullDuplexAudioCapture : Closeable {
    private companion object {
        const val TAG = "Talk2U/FullDuplex"
        const val SAMPLE_RATE = 16_000
        const val FRAME_MILLIS = 20
    }

    @Volatile private var record: AudioRecord? = null
    private var echoCanceler: AcousticEchoCanceler? = null
    private var noiseSuppressor: NoiseSuppressor? = null
    private var gainControl: AutomaticGainControl? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile private var running = false
    @Volatile private var sink: EventChannel.EventSink? = null
    @Volatile private var aecEnabled = false
    @Volatile private var nsEnabled = false
    @Volatile private var agcEnabled = false
    @Volatile private var lastError: String? = null

    fun attachSink(value: EventChannel.EventSink?) {
        sink = value
        if (value == null && running) stop()
    }

    fun capabilities(): Map<String, Any?> = mapOf(
        "supported" to true,
        "apiLevel" to Build.VERSION.SDK_INT,
        "sampleRate" to SAMPLE_RATE,
        "frameMillis" to FRAME_MILLIS,
        "source" to "VOICE_COMMUNICATION",
        "echoCancelerAvailable" to AcousticEchoCanceler.isAvailable(),
        "noiseSuppressorAvailable" to NoiseSuppressor.isAvailable(),
        "gainControlAvailable" to AutomaticGainControl.isAvailable(),
        "echoCancelerEnabled" to aecEnabled,
        "noiseSuppressorEnabled" to nsEnabled,
        "gainControlEnabled" to agcEnabled,
        "lastError" to lastError,
    )

    @SuppressLint("MissingPermission")
    @Synchronized
    fun start(): Map<String, Any?> {
        if (running) return capabilities()
        lastError = null
        val frameSamples = SAMPLE_RATE * FRAME_MILLIS / 1000
        val minBuffer = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minBuffer <= 0) {
            lastError = "AudioRecord rejected 16 kHz mono PCM16"
            return capabilities()
        }
        val bufferBytes = maxOf(minBuffer, frameSamples * 2 * 4)
        val created = try {
            AudioRecord(
                MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                bufferBytes,
            )
        } catch (error: Throwable) {
            lastError = error.message ?: error.javaClass.simpleName
            Log.e(TAG, "AudioRecord creation failed", error)
            return capabilities()
        }
        if (created.state != AudioRecord.STATE_INITIALIZED) {
            lastError = "AudioRecord failed to initialize"
            created.release()
            return capabilities()
        }
        record = created
        try {
            attachEffects(created.audioSessionId)
            created.startRecording()
            check(created.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
                "AudioRecord did not enter the recording state"
            }
        } catch (error: Exception) {
            lastError = error.message ?: error.javaClass.simpleName
            releaseResources()
            return capabilities()
        }
        running = true
        Thread({ drain(created, frameSamples) }, "talk2u-full-duplex-capture").start()
        return capabilities()
    }

    @Synchronized
    fun stop() {
        running = false
        releaseResources()
    }

    private fun attachEffects(sessionId: Int) {
        aecEnabled = false
        nsEnabled = false
        agcEnabled = false
        if (sessionId <= 0) return
        if (AcousticEchoCanceler.isAvailable()) {
            echoCanceler = runCatching { AcousticEchoCanceler.create(sessionId) }.getOrNull()
            aecEnabled = echoCanceler?.let { effect ->
                runCatching {
                    effect.enabled = true
                    effect.enabled
                }.getOrDefault(false)
            } == true
        }
        if (NoiseSuppressor.isAvailable()) {
            noiseSuppressor = runCatching { NoiseSuppressor.create(sessionId) }.getOrNull()
            nsEnabled = noiseSuppressor?.let { effect ->
                runCatching {
                    effect.enabled = true
                    effect.enabled
                }.getOrDefault(false)
            } == true
        }
        if (AutomaticGainControl.isAvailable()) {
            gainControl = runCatching { AutomaticGainControl.create(sessionId) }.getOrNull()
            agcEnabled = gainControl?.let { effect ->
                runCatching {
                    effect.enabled = true
                    effect.enabled
                }.getOrDefault(false)
            } == true
        }
        Log.i(
            TAG,
            "audio session=$sessionId aec=$aecEnabled ns=$nsEnabled agc=$agcEnabled",
        )
    }

    private fun drain(active: AudioRecord, frameSamples: Int) {
        runCatching { Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO) }
        val buffer = ShortArray(frameSamples)
        val pendingFrames = Semaphore(25)
        var framesUntilConfigurationCheck = 0
        try {
            while (running && record === active) {
                val read = active.read(buffer, 0, frameSamples)
                check(read > 0) { "AudioRecord read failed ($read)" }
                if (Build.VERSION.SDK_INT >= 29 && framesUntilConfigurationCheck-- <= 0) {
                    framesUntilConfigurationCheck = 1000 / FRAME_MILLIS
                    check(active.activeRecordingConfiguration?.isClientSilenced != true) {
                        "Android silenced the microphone input"
                    }
                }
                val target = sink ?: continue
                check(pendingFrames.tryAcquire()) { "Audio frame delivery stalled" }
                val payload = ByteArray(read * 2)
                for (index in 0 until read) {
                    val sample = buffer[index].toInt()
                    payload[index * 2] = sample.toByte()
                    payload[index * 2 + 1] = (sample shr 8).toByte()
                }
                mainHandler.post {
                    try {
                        if (running && record === active && sink === target) {
                            runCatching { target.success(payload) }
                        }
                    } finally {
                        pendingFrames.release()
                    }
                }
            }
        } catch (error: Exception) {
            mainHandler.post {
                if (!running || record !== active) return@post
                val message = error.message ?: error.javaClass.simpleName
                lastError = message
                stop()
                runCatching { sink?.error("microphone_capture_failed", message, null) }
            }
        }
    }

    private fun releaseResources() {
        echoCanceler?.let { runCatching { it.enabled = false; it.release() } }
        noiseSuppressor?.let { runCatching { it.enabled = false; it.release() } }
        gainControl?.let { runCatching { it.enabled = false; it.release() } }
        echoCanceler = null
        noiseSuppressor = null
        gainControl = null
        aecEnabled = false
        nsEnabled = false
        agcEnabled = false
        val active = record
        record = null
        active?.let {
            runCatching { if (active.recordingState == AudioRecord.RECORDSTATE_RECORDING) active.stop() }
            runCatching { active.release() }
        }
    }

    override fun close() {
        stop()
        sink = null
    }
}
