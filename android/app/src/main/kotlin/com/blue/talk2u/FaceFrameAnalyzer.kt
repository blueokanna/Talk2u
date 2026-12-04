package com.blue.talk2u

import android.media.Image
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import java.io.File
import java.util.concurrent.Executors
import android.media.ImageReader
import android.os.SystemClock
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions

/** Accessed on the main looper. ML Kit schedules inference on its own executor. */
internal class FaceFrameAnalyzer(
    private val context: Context,
    private val reader: ImageReader,
    private val inferenceGate: CompanionInferenceGate,
    private val rotation: () -> Int,
    private val onFrame: (Int, Map<String, Double>?, Double) -> Unit,
    private val onFailure: () -> Unit,
) {
    private val detector = FaceDetection.getClient(FaceDetectorOptions.Builder()
        .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
        .build())
    private var busy = false
    private var closed = false
    private var nextFrameAt = 0L
    private val power = context.getSystemService(PowerManager::class.java)
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val pixels = FloatArray(4096)
    private var handle = 0L // Accessed on the worker only
    private lateinit var verifiedModel: File // Accessed on the worker only
    private var ready = false

    init {
        worker.execute {
            runCatching { FerPlus.verifiedFile(context) }.fold({ file ->
                verifiedModel = file
                main.post { ready = true }
            }, { error ->
                Log.w("Talk2UFerPlus", "Model verification failed", error)
                main.post { if (!closed) onFailure() }
            })
        }
    }

    fun analyze() {
        if (closed) return
        val frame = try {
            if (busy) reader.acquireNextImage() else reader.acquireLatestImage()
        } catch (_: IllegalStateException) {
            onFailure()
            return
        } ?: return
        val started = SystemClock.elapsedRealtime()
        if (!ready || busy || started < nextFrameAt) { frame.close(); return }
        busy = true
        try {
            val angle = rotation()
            val sideways = angle == 90 || angle == 270
            val width = (if (sideways) frame.height else frame.width).toDouble()
            val height = (if (sideways) frame.width else frame.height).toDouble()
            val brightness = sampleLuma(frame)
            detector.process(InputImage.fromMediaImage(frame, angle)).addOnCompleteListener { task ->
                var queued = false
                try {
                    if (!closed && task.isSuccessful) {
                        if (rotation() != angle) return@addOnCompleteListener
                        val faces = task.result
                        val primary = faces.maxByOrNull { it.boundingBox.width().toLong() * it.boundingBox.height() }
                        val position = primary?.let { face ->
                            val box = face.boundingBox
                            mirroredFace(box.left / width, box.top / height, box.right / width, box.bottom / height,
                                0)
                        }
                        if (position != null && faces.size == 1) {
                            FerPlus.sample(frame, primary.boundingBox, angle, pixels)
                            worker.execute {
                                val result = runCatching {
                                    inferenceGate.tryClassify {
                                        if (handle == 0L) handle = FerPlus.load(context, verifiedModel)
                                        FerPlus.predict(handle, pixels)
                                    }
                                }
                                main.post {
                                    try {
                                        if (!closed && rotation() == angle) result.fold({ scores ->
                                            val face = if (scores == null) position else position + mapOf(
                                                "smile" to scores[1].toDouble(), "sadness" to scores[3].toDouble(),
                                            )
                                            onFrame(1, face, brightness)
                                        }, { error ->
                                            Log.w("Talk2UFerPlus", "Classification failed", error)
                                            onFailure()
                                        })
                                    } finally { finishFrame(started) }
                                }
                            }
                            queued = true
                        } else onFrame(faces.size, position, brightness)
                    } else if (!closed) onFailure()
                } catch (error: RuntimeException) {
                    Log.w("Talk2UFerPlus", "Camera frame analysis failed", error)
                    if (!closed) onFailure()
                } finally {
                    frame.close()
                    if (!queued) finishFrame(started)
                }
            }
        } catch (_: RuntimeException) {
            frame.close()
            busy = false
            onFailure()
        }
    }

    private fun finishFrame(started: Long) {
        busy = false
        if (closed) {
            release()
            return
        }
        val elapsed = SystemClock.elapsedRealtime() - started
        val thermal = if (Build.VERSION.SDK_INT >= 29) power.currentThermalStatus else 0
        val minimumInterval = when {
            thermal >= PowerManager.THERMAL_STATUS_SEVERE -> 1000L
            thermal >= PowerManager.THERMAL_STATUS_MODERATE || power.isPowerSaveMode -> 500L
            else -> 200L
        }
        nextFrameAt = started + (elapsed * 3).coerceIn(minimumInterval, 1200L)
    }

    // 64 luma samples from the camera's existing Y plane. Exposure belongs to
    // the camera, so this is frame brightness, never a lux measurement.
    private fun sampleLuma(frame: Image): Double {
        val plane = frame.planes[0]
        val buffer = plane.buffer
        var sum = 0
        for (row in 0 until 8) for (column in 0 until 8) {
            val y = (2 * row + 1) * frame.height / 16
            val x = (2 * column + 1) * frame.width / 16
            sum += buffer.get(buffer.position() + y * plane.rowStride + x * plane.pixelStride).toInt() and 255
        }
        return sum / (64.0 * 255)
    }

    fun close() {
        if (closed) return
        closed = true
        reader.setOnImageAvailableListener(null, null)
        if (!busy) release()
    }

    private fun release() {
        worker.execute { if (handle != 0L) FerPlus.close(handle) }
        worker.shutdown()
        detector.close()
        reader.close()
    }
}
