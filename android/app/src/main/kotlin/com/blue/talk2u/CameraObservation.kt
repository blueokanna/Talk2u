package com.blue.talk2u

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.graphics.Rect
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import android.media.ImageReader
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.view.Surface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/** Opt-in, on-device observation. Only numerical summaries cross the Flutter channel. */
internal class CameraObservation(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val inferenceGate: CompanionInferenceGate,
) {
    companion object {
        const val PERMISSION_REQUEST = 48120
        private const val EVENT_INTERVAL_MS = 200L
        private const val START_TIMEOUT_MS = 10_000L
        private const val METADATA_TIMEOUT_MS = 5_000L
    }

    private val main = Handler(Looper.getMainLooper())
    private val methods = MethodChannel(messenger, "talk2u/camera_observation")
    private val events = EventChannel(messenger, "talk2u/camera_observation/events")
    private var sink: EventChannel.EventSink? = null
    private var foreground = false
    private var closed = false
    private var desired = false
    private var permissionPending = false
    private var generation = 0
    private var device: CameraDevice? = null
    private var session: CameraCaptureSession? = null
    private var reader: ImageReader? = null
    private var analyzer: FaceFrameAnalyzer? = null
    private var source = "android_camera2_hardware_face_detection"
    private var imageThread: HandlerThread? = null
    private var lastEventAt = 0L
    private var lastMetadataAt = 0L
    private var timeout: Runnable? = null
    private var sequence = 0L
    private var latest: Map<String, Any?> = state("idle")

    init {
        methods.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> result.success(start())
                "stop" -> result.success(stop())
                else -> result.notImplemented()
            }
        }
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                sink = events
                if (desired) events?.success(latest)
            }
            override fun onCancel(arguments: Any?) {
                sink = null
                stop("listener_detached")
            }
        })
    }

    fun onResume() {
        if (closed) return
        foreground = true
        if (desired && !permissionPending && latest["status"] == "requestingPermission" &&
            activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) openCamera()
    }

    fun onPause() {
        foreground = false
        if (!permissionPending) stop("background")
    }

    fun onStop() { if (desired) stop("background") }

    fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false
        if (!permissionPending) return true
        permissionPending = false
        if (closed || !desired) return true
        val index = permissions.indexOf(Manifest.permission.CAMERA)
        val granted = index >= 0 && grantResults.getOrNull(index) == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            desired = false
            releaseCamera()
            publish(state("permissionDenied", "camera_permission_denied"))
        } else if (desired && foreground) {
            openCamera()
        }
        return true
    }

    fun start(): Map<String, Any?> {
        if (closed) return state("error", "closed")
        if (!foreground || activity.isFinishing || activity.isDestroyed) {
            publish(state("stopped", "background"))
            return latest
        }
        if (desired) return latest
        if (FerPlus.file(activity).length() != FerPlus.bytes) {
            publish(state("unsupported", "ferplus_missing"))
            return latest
        }
        desired = true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            activity.checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            publish(state("requestingPermission"))
            if (!permissionPending) {
                permissionPending = true
                try {
                    activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), PERMISSION_REQUEST)
                } catch (_: RuntimeException) {
                    permissionPending = false
                    fail("error", "permission_request_failed")
                }
            }
        } else {
            openCamera()
        }
        return latest
    }

    fun stop(reason: String = "user"): Map<String, Any?> {
        desired = false
        releaseCamera()
        if (!closed) publish(state("stopped", reason))
        return latest
    }

    fun close() {
        if (closed) return
        stop("closed")
        closed = true
        sink = null
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
    }

    private fun openCamera() {
        if (!desired || !foreground || closed) return
        releaseCamera()
        val token = generation
        publish(state("starting"))
        try {
            val manager = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            val memory = activity.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            val classify = !memory.isLowRamDevice && memory.memoryClass >= 192
            var metadataEnabled = false
            // Do not silently use the rear camera: this feature observes the consenting user.
            val candidate = manager.cameraIdList.asSequence().map { it to manager.getCameraCharacteristics(it) }
                .firstOrNull { (_, c) ->
                    c.get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_FRONT &&
                        (classify || ((c.get(CameraCharacteristics.STATISTICS_INFO_MAX_FACE_COUNT) ?: 0) > 0 &&
                        c.get(CameraCharacteristics.STATISTICS_INFO_AVAILABLE_FACE_DETECT_MODES)
                            ?.any { it == CaptureRequest.STATISTICS_FACE_DETECT_MODE_SIMPLE ||
                                it == CaptureRequest.STATISTICS_FACE_DETECT_MODE_FULL } == true))
                }
            if (candidate == null) {
                fail("unsupported", "front_camera_hardware_face_detection_unavailable")
                return
            }
            val (id, characteristics) = candidate
            val modes = characteristics.get(CameraCharacteristics.STATISTICS_INFO_AVAILABLE_FACE_DETECT_MODES) ?: intArrayOf()
            // SIMPLE supplies bounds without tracking identifiers or face landmarks.
            val mode = if (classify) CaptureRequest.STATISTICS_FACE_DETECT_MODE_OFF else if (modes.contains(CaptureRequest.STATISTICS_FACE_DETECT_MODE_SIMPLE))
                CaptureRequest.STATISTICS_FACE_DETECT_MODE_SIMPLE else CaptureRequest.STATISTICS_FACE_DETECT_MODE_FULL
            val activeArray = characteristics.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
            val sizes = characteristics.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
                ?.getOutputSizes(ImageFormat.YUV_420_888)
            val size = sizes?.filter { it.width > 0 && it.height > 0 }?.minByOrNull {
                val pixels = it.width.toLong() * it.height
                if (classify) kotlin.math.abs(pixels - 640L * 480) else pixels
            }
            if (activeArray == null || size == null) {
                fail("unsupported", "camera_metadata_or_output_unavailable")
                return
            }
            val sensorOrientation = characteristics.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0
            val fps = characteristics.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
                ?.filter { it.upper in 10..15 }
                ?.minWithOrNull(compareByDescending<android.util.Range<Int>> { it.upper }.thenBy { it.lower })
            val output = ImageReader.newInstance(size.width, size.height, ImageFormat.YUV_420_888, 2)
            reader = output
            source = if (classify) "android_mlkit_ferplus" else "android_camera2_hardware_face_detection"
            if (classify) {
                val analysis = try {
                    FaceFrameAnalyzer(activity.applicationContext, output, inferenceGate, { rotationAngle(sensorOrientation) }, { count, face, luma ->
                        if (isCurrent(token)) {
                            lastMetadataAt = SystemClock.elapsedRealtime()
                            publish(state("observing", count = count, face = face, luma = luma))
                        }
                    }, { if (isCurrent(token)) fail("error", "ferplus_unavailable") })
                } catch (_: RuntimeException) { fail("error", "ferplus_unavailable"); return }
                analyzer = analysis
                output.setOnImageAvailableListener({ analysis.analyze() }, main)
            } else {
                val worker = HandlerThread("talk2u-camera-drain").also { it.start() }
                imageThread = worker
                Handler(worker.looper).post {
                    val verified = runCatching { FerPlus.verifiedFile(activity) }.isSuccess
                    main.post {
                        if (isCurrent(token)) {
                            if (verified) metadataEnabled = true else fail("unsupported", "ferplus_missing")
                        }
                    }
                }
                output.setOnImageAvailableListener({ images ->
                    try { images.acquireLatestImage()?.close() } catch (_: IllegalStateException) { }
                }, Handler(worker.looper))
            }
            val openingTimeout = Runnable {
                if (isCurrent(token)) fail("error", "camera_start_timeout")
            }
            timeout = openingTimeout
            main.postDelayed(openingTimeout, START_TIMEOUT_MS)
            manager.openCamera(id, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    if (!isCurrent(token)) { camera.close(); return }
                    device = camera
                    try {
                        @Suppress("DEPRECATION")
                        camera.createCaptureSession(listOf(output.surface), object : CameraCaptureSession.StateCallback() {
                            override fun onConfigured(configured: CameraCaptureSession) {
                                if (!isCurrent(token)) { configured.close(); return }
                                session = configured
                                try {
                                    val request = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                                        addTarget(output.surface)
                                        set(CaptureRequest.CONTROL_MODE, CaptureRequest.CONTROL_MODE_AUTO)
                                        fps?.let { set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, it) }
                                        set(CaptureRequest.STATISTICS_FACE_DETECT_MODE, mode)
                                        set(CaptureRequest.SCALER_CROP_REGION, activeArray)
                                    }.build()
                                    configured.setRepeatingRequest(request, if (classify) null else object : CameraCaptureSession.CaptureCallback() {
                                        override fun onCaptureCompleted(s: CameraCaptureSession, r: CaptureRequest, result: TotalCaptureResult) {
                                            if (!isCurrent(token) || !metadataEnabled) return
                                            observe(result, activeArray, sensorOrientation)
                                        }
                                    }, main)
                                    timeout?.let(main::removeCallbacks)
                                    lastMetadataAt = SystemClock.elapsedRealtime()
                                    armMetadataWatchdog(token)
                                } catch (_: Exception) {
                                    if (isCurrent(token)) fail("error", "capture_start_failed")
                                }
                            }
                            override fun onConfigureFailed(configured: CameraCaptureSession) {
                                configured.close()
                                if (isCurrent(token)) fail("error", "camera_session_failed")
                            }
                        }, main)
                    } catch (_: Exception) {
                        if (isCurrent(token)) fail("error", "camera_session_failed")
                    }
                }
                override fun onDisconnected(camera: CameraDevice) {
                    camera.close()
                    if (isCurrent(token)) fail("error", "camera_disconnected")
                }
                override fun onError(camera: CameraDevice, error: Int) {
                    camera.close()
                    if (isCurrent(token)) fail("error", "camera_device_error_$error")
                }
            }, main)
        } catch (_: SecurityException) {
            fail("permissionDenied", "camera_permission_denied")
        } catch (_: Exception) {
            fail("error", "camera_unavailable")
        }
    }

    private fun armMetadataWatchdog(token: Int) {
        val watchdog = object : Runnable {
            override fun run() {
                if (!isCurrent(token)) return
                val deadline = if (latest["status"] == "starting") 60_000L else METADATA_TIMEOUT_MS
                if (SystemClock.elapsedRealtime() - lastMetadataAt >= deadline) {
                    fail("error", "observation_timeout")
                } else main.postDelayed(this, 1_000L)
            }
        }
        timeout = watchdog
        main.postDelayed(watchdog, 1_000L)
    }

    private fun observe(result: TotalCaptureResult, activeArray: Rect, sensorOrientation: Int) {
        val now = SystemClock.elapsedRealtime()
        if (lastEventAt != 0L && now - lastEventAt < EVENT_INTERVAL_MS) return
        val faces = result.get(CaptureResult.STATISTICS_FACES) ?: return
        val appliedMode = result.get(CaptureResult.STATISTICS_FACE_DETECT_MODE)
        if (appliedMode != CaptureResult.STATISTICS_FACE_DETECT_MODE_SIMPLE &&
            appliedMode != CaptureResult.STATISTICS_FACE_DETECT_MODE_FULL) return
        lastMetadataAt = now
        lastEventAt = now
        val crop = result.get(CaptureResult.SCALER_CROP_REGION) ?: activeArray
        if (crop.width() <= 0 || crop.height() <= 0) return
        var count = 0
        var largest: Rect? = null
        var largestArea = 0L
        for (face in faces) {
            val bounds = face.bounds
            if (face.score <= 0 || !Rect.intersects(bounds, crop)) continue
            count++
            val area = bounds.width().toLong() * bounds.height()
            if (area > largestArea) { largest = bounds; largestArea = area }
        }
        val primary = largest?.let { bounds ->
            val width = crop.width().toDouble()
            val height = crop.height().toDouble()
            mirroredFace((bounds.left - crop.left) / width, (bounds.top - crop.top) / height,
                (bounds.right - crop.left) / width, (bounds.bottom - crop.top) / height, rotationAngle(sensorOrientation))
        }
        publish(state("observing", count = count, face = primary))
    }

    private fun isCurrent(token: Int) = !closed && foreground && desired && token == generation

    @Suppress("DEPRECATION")
    private fun rotationAngle(sensorOrientation: Int): Int {
        val degrees = when (activity.windowManager.defaultDisplay.rotation) {
            Surface.ROTATION_90 -> 90; Surface.ROTATION_180 -> 180; Surface.ROTATION_270 -> 270; else -> 0
        }
        return (sensorOrientation + degrees) % 360
    }

    private fun releaseCamera() {
        generation++
        timeout?.let(main::removeCallbacks)
        timeout = null
        val oldSession = session
        session = null
        runCatching { oldSession?.stopRepeating() }
        runCatching { oldSession?.abortCaptures() }
        runCatching { oldSession?.close() }
        runCatching { device?.close() }
        device = null
        val analysis = analyzer
        analyzer = null
        if (analysis != null) analysis.close() else runCatching { reader?.close() }
        reader = null
        imageThread?.quitSafely()
        imageThread = null
        lastEventAt = 0L
    }

    private fun fail(status: String, reason: String) {
        desired = false
        releaseCamera()
        publish(state(status, reason))
    }

    private fun state(status: String, reason: String? = null, count: Int = 0,
        face: Map<String, Double>? = null, luma: Double? = null): Map<String, Any?> = mapOf(
        "status" to status,
        "sequence" to ++sequence,
        "reason" to reason,
        "faceCount" to count,
        "primaryFace" to face,
        "luma" to luma,
        "timestampMillis" to SystemClock.elapsedRealtime(),
        "source" to source,
        "livenessVerified" to false,
    )

    private fun publish(value: Map<String, Any?>) {
        latest = value
        sink?.success(value)
    }
}
