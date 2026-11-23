package com.blue.talk2u

import android.media.Image
import android.media.ImageReader
import android.os.SystemClock
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions

/** Accessed on the main looper. ML Kit schedules inference on its own executor. */
internal class FaceFrameAnalyzer(
    private val reader: ImageReader,
    private val rotation: () -> Int,
    private val onFrame: (Int, Map<String, Double>?, Double) -> Unit,
    private val onFailure: () -> Unit,
) {
    private val detector = FaceDetection.getClient(FaceDetectorOptions.Builder()
        .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
        .setClassificationMode(FaceDetectorOptions.CLASSIFICATION_MODE_ALL)
        .build())
    private var busy = false
    private var closed = false
    private var nextFrameAt = 0L

    fun analyze() {
        if (closed) return
        val frame = try {
            if (busy) reader.acquireNextImage() else reader.acquireLatestImage()
        } catch (_: IllegalStateException) {
            onFailure()
            return
        } ?: return
        val started = SystemClock.elapsedRealtime()
        if (busy || started < nextFrameAt) { frame.close(); return }
        busy = true
        try {
            val angle = rotation()
            val sideways = angle == 90 || angle == 270
            val width = (if (sideways) frame.height else frame.width).toDouble()
            val height = (if (sideways) frame.width else frame.height).toDouble()
            val brightness = sampleLuma(frame)
            detector.process(InputImage.fromMediaImage(frame, angle)).addOnCompleteListener { task ->
                try {
                    if (!closed && task.isSuccessful) {
                        if (rotation() != angle) return@addOnCompleteListener
                        val faces = task.result
                        val primary = faces.maxByOrNull { it.boundingBox.width().toLong() * it.boundingBox.height() }
                        val position = primary?.let { face ->
                            val box = face.boundingBox
                            mirroredFace(box.left / width, box.top / height, box.right / width, box.bottom / height,
                                0, face.smilingProbability)
                        }
                        onFrame(faces.size, position, brightness)
                    } else if (!closed) onFailure()
                } finally {
                    frame.close()
                    busy = false
                    val latency = SystemClock.elapsedRealtime() - started
                    nextFrameAt = started + (latency * 3).coerceIn(200L, 1200L)
                    if (closed) release()
                }
            }
        } catch (_: RuntimeException) {
            frame.close()
            busy = false
            onFailure()
        }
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
        closed = true
        reader.setOnImageAvailableListener(null, null)
        if (!busy) release()
    }

    private fun release() {
        detector.close()
        reader.close()
    }
}
