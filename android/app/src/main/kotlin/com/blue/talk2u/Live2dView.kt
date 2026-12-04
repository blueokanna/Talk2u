package com.blue.talk2u

import android.content.Context
import android.content.res.AssetManager
import android.graphics.SurfaceTexture
import android.net.Uri
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.system.Os
import android.system.OsConstants
import android.util.Log
import android.view.Choreographer
import android.view.Surface
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.util.concurrent.Executors
import androidx.lifecycle.Lifecycle
import org.json.JSONObject

internal object GpuBackendProbe {
    private val loadError: String?
    private val loaded: Boolean
    private val cachedResult: JSONObject by lazy {
        if (!loaded) {
            JSONObject()
                    .put("schemaVersion", 2)
                    .put("preferredNativeBackend", "none")
                    .put("error", loadError ?: "GPU probe library is unavailable")
        } else {
            runCatching { JSONObject(nativeProbe()) }.getOrElse { error ->
                JSONObject()
                        .put("schemaVersion", 2)
                        .put("preferredNativeBackend", "none")
                        .put("error", error.message ?: "GPU probe failed")
            }
        }
    }

    init {
        var failure: String? = null
        loaded =
                try {
                    System.loadLibrary("talk2u_gpu_probe")
                    true
                } catch (error: UnsatisfiedLinkError) {
                    failure = error.message
                    false
                }
        loadError = failure
    }

    private external fun nativeProbe(): String

    fun diagnostics(): JSONObject = JSONObject(cachedResult.toString())
}

internal object Live2dNativeBridge {
    init {
        System.loadLibrary("talk2u_live2d")
    }

    external fun nativeLatestMocVersion(): Int
    external fun nativeCreate(
            assets: AssetManager,
            modelPath: String,
            resourceRoot: String,
            backgroundColor: Int,
    ): Long
    external fun nativePrepare(handle: Long)
    external fun nativeSurfaceCreated(
            handle: Long,
            surface: Surface,
            width: Int,
            height: Int,
            textures: Live2dTextures,
    )
    external fun nativeSurfaceChanged(handle: Long, width: Int, height: Int, textures: Live2dTextures)
    external fun nativeSurfaceDestroyed(handle: Long)
    external fun nativeDrawFrame(handle: Long): Int
    external fun nativeSetRenderPolicy(handle: Long, active: Boolean, reducedMotion: Boolean)
    external fun nativeSetBackgroundColor(handle: Long, backgroundColor: Int)
    external fun nativeSetGaze(handle: Long, x: Float, y: Float, tracking: Boolean)
    external fun nativeSetAttention(handle: Long, phase: Int)
    external fun nativeHitTest(handle: Long, x: Float, y: Float): String
    external fun nativeSetMouth(handle: Long, value: Float)
    external fun nativeSetSpeaking(handle: Long, value: Boolean)
    external fun nativeMotion(handle: Long, group: String, index: Int)
    external fun nativeExpression(handle: Long, name: String)
    external fun nativeResetExpression(handle: Long)
    external fun nativeDiagnostics(handle: Long): String
    external fun nativeDestroy(handle: Long)
}

class Live2dViewFactory(
        private val context: Context,
        private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context?, viewId: Int, args: Any?): PlatformView {
        val creationParams = args as? Map<*, *> ?: emptyMap<String, Any>()
        return Live2dView(this.context, messenger, viewId, creationParams)
    }
}

private data class Live2dCue(
        val group: String?,
        val index: Int,
        val expression: String?,
)

private object Live2dViewCoordinator {
    private var active: Live2dView? = null
    private var pendingReleases = 0
    private val afterRelease = mutableListOf<() -> Unit>()

    // All calls run on the main thread. New EGL targets wait asynchronously for
    // retiring render threads to relinquish Cubism's process-wide graphics state.
    fun beginRelease() { pendingReleases++ }

    fun endRelease() {
        pendingReleases--
        if (pendingReleases == 0) {
            val actions = afterRelease.toList()
            afterRelease.clear()
            actions.forEach { it() }
        }
    }

    fun whenReleased(action: () -> Unit) {
        if (pendingReleases == 0) action() else afterRelease.add(action)
    }

    @Synchronized
    fun activate(view: Live2dView) {
        if (active === view) return
        active?.retireForReplacement()
        active = view
    }

    @Synchronized
    fun release(view: Live2dView) {
        if (active === view) active = null
    }
}

private class ManagedLive2dVulkanTextureView(
        context: Context,
        private val callbacks: Callbacks,
) : TextureView(context), TextureView.SurfaceTextureListener {
    interface Callbacks {
        fun onSurfaceCreated(surface: Surface, width: Int, height: Int)
        fun onSurfaceChanged(width: Int, height: Int)
        fun onSurfaceDestroyed()
        /** True when presentation was deferred and even a still pose needs another vsync. */
        fun onDrawFrame(): Boolean
        fun onDetached()
    }

    private val renderThread = HandlerThread("talk2u-live2d-vulkan").apply { start() }
    private val renderHandler = Handler(renderThread.looper)
    @Volatile private var resumed = true
    @Volatile private var attached = false
    @Volatile private var stopped = false
    private var frameScheduled = false
    private var continuous = true
    private var highRefreshRate = true
    private var nextAnimationFrameAt = 0L
    private var dirty = true
    @Volatile private var visibleToUser = true
    @Volatile private var nativeSurfaceCreated = false
    private var activeSurfaceTexture: SurfaceTexture? = null
    private var activeSurface: Surface? = null
    private var pendingWidth = 0
    private var pendingHeight = 0
    private lateinit var choreographer: Choreographer
    private val frameCallback =
            Choreographer.FrameCallback { vsyncNanos ->
                frameScheduled = false
                if (!stopped && resumed && attached && visibleToUser && nativeSurfaceCreated) {
                    if (pendingWidth > 0 || !continuous || highRefreshRate ||
                        vsyncNanos + VSYNC_TOLERANCE_NANOS >= nextAnimationFrameAt
                    ) {
                        if (pendingWidth > 0) {
                            callbacks.onSurfaceChanged(pendingWidth, pendingHeight)
                            pendingWidth = 0
                        }
                        if (continuous && !highRefreshRate) {
                            // Keep the cadence across small vsync jitter and rebase after a stall.
                            if (vsyncNanos - nextAnimationFrameAt >= INLINE_FRAME_INTERVAL_NANOS) {
                                nextAnimationFrameAt = vsyncNanos
                            }
                            nextAnimationFrameAt += INLINE_FRAME_INTERVAL_NANOS
                        }
                        dirty = callbacks.onDrawFrame()
                    }
                }
                scheduleFrame()
            }

    init {
        isOpaque = true
        surfaceTextureListener = this
        renderHandler.post {
            choreographer = Choreographer.getInstance()
            scheduleFrame()
        }
    }

    fun queueEvent(action: () -> Unit) {
        if (!stopped) renderHandler.post(action)
    }

    fun setContinuous(value: Boolean) {
        renderHandler.post {
            continuous = value
            dirty = true
            scheduleFrame()
        }
    }

    fun setHighRefreshRate(enabled: Boolean) {
        if (android.os.Build.VERSION.SDK_INT >= 35) {
            val rate = if (enabled) View.REQUESTED_FRAME_RATE_CATEGORY_HIGH else INLINE_FRAME_RATE
            if (requestedFrameRate != rate) requestedFrameRate = rate
        }
        renderHandler.post {
            if (highRefreshRate == enabled) return@post
            highRefreshRate = enabled
            nextAnimationFrameAt = 0L
        }
    }

    fun requestFrame() {
        renderHandler.post {
            dirty = true
            scheduleFrame()
        }
    }

    fun onResume() {
        resumed = true
        requestFrame()
    }

    fun hasNativeSurface(): Boolean = nativeSurfaceCreated

    fun onPause() {
        resumed = false
        renderHandler.post {
            if (::choreographer.isInitialized && frameScheduled) {
                choreographer.removeFrameCallback(frameCallback)
                frameScheduled = false
            }
        }
    }

    private fun scheduleFrame() {
        if (stopped ||
                        !resumed ||
                        !attached ||
                        !visibleToUser ||
                        (!continuous && !dirty) ||
                        !nativeSurfaceCreated ||
                        frameScheduled ||
                        !::choreographer.isInitialized
        )
                return
        frameScheduled = true
        choreographer.postFrameCallback(frameCallback)
    }

    override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) {
        val surface = Surface(texture)
        renderHandler.post {
            if (stopped || !surface.isValid) {
                surface.release()
                return@post
            }
            releaseActiveSurface()
            activeSurfaceTexture = texture
            activeSurface = surface
            callbacks.onSurfaceCreated(surface, width.coerceAtLeast(1), height.coerceAtLeast(1))
            nativeSurfaceCreated = true
            dirty = true
            scheduleFrame()
        }
    }

    override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, width: Int, height: Int) {
        renderHandler.post {
            if (!stopped && nativeSurfaceCreated && activeSurfaceTexture === texture && width > 0 && height > 0) {
                pendingWidth = width
                pendingHeight = height
                dirty = true
                scheduleFrame()
            }
        }
    }

    override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
        // Retain the texture until Vulkan has stopped presenting to its Surface.
        val queued = renderHandler.post {
            try {
                if (activeSurfaceTexture === texture) releaseActiveSurface()
            } finally {
                texture.release()
            }
        }
        if (!queued) texture.release() // The render thread already shut down.
        return false
    }

    override fun onSurfaceTextureUpdated(texture: SurfaceTexture) = Unit

    private fun releaseActiveSurface() {
        if (nativeSurfaceCreated) callbacks.onSurfaceDestroyed()
        nativeSurfaceCreated = false
        pendingWidth = 0
        activeSurfaceTexture = null
        activeSurface?.release()
        activeSurface = null
        if (::choreographer.isInitialized && frameScheduled) {
            choreographer.removeFrameCallback(frameCallback)
            frameScheduled = false
        }
    }

    fun shutdown(releaseNative: () -> Unit) {
        if (stopped) return
        stopped = true
        resumed = false
        // FIFO behind queued JNI operations; never wait on the Flutter/UI thread.
        renderHandler.post {
            try {
                releaseActiveSurface()
            } finally {
                try {
                    releaseNative()
                } finally {
                    renderThread.quitSafely()
                }
            }
        }
    }

    override fun onVisibilityChanged(changedView: View, visibility: Int) {
        super.onVisibilityChanged(changedView, visibility)
        visibleToUser = isShown && windowVisibility == View.VISIBLE
        // View constructors can invoke this before renderHandler is initialized.
        if (isAttachedToWindow) requestFrame()
    }

    override fun onWindowVisibilityChanged(visibility: Int) {
        super.onWindowVisibilityChanged(visibility)
        visibleToUser = isShown && visibility == View.VISIBLE
        if (isAttachedToWindow) requestFrame()
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        attached = true
        visibleToUser = isShown && windowVisibility == View.VISIBLE
        requestFrame()
    }

    override fun onDetachedFromWindow() {
        attached = false
        renderHandler.post {
            if (::choreographer.isInitialized && frameScheduled) {
                choreographer.removeFrameCallback(frameCallback)
                frameScheduled = false
            }
        }
        callbacks.onDetached()
        super.onDetachedFromWindow()
    }

    companion object {
        private const val INLINE_FRAME_RATE = 60f
        private const val INLINE_FRAME_INTERVAL_NANOS = 1_000_000_000L / 60
        private const val VSYNC_TOLERANCE_NANOS = 1_000_000L
    }
}

private class ResourceUsageSampler {
    private var previousCpuTicks: Long? = null
    private var previousElapsedNanos: Long? = null
    private val clockTicksPerSecond =
            runCatching { Os.sysconf(OsConstants._SC_CLK_TCK).coerceAtLeast(1L) }.getOrDefault(100L)

    fun sample(): JSONObject {
        val result = JSONObject()
        result.put("cpu", sampleCpu())
        result.put("gpu", sampleGpu())
        result.put(
                "npu",
                JSONObject()
                        .put("available", false)
                        .put("scope", "device")
                        .put(
                                "reason",
                                "Android and QNN do not expose global NPU utilization to applications"
                        ),
        )
        result.put("sampledAtElapsedMs", SystemClock.elapsedRealtime())
        return result
    }

    private fun sampleCpu(): JSONObject {
        val now = SystemClock.elapsedRealtimeNanos()
        val ticks =
                runCatching {
                            val stat = File("/proc/self/stat").readText(Charsets.US_ASCII)
                            val fields = stat.substring(stat.lastIndexOf(')') + 2).split(' ')
                            fields[11].toLong() + fields[12].toLong()
                        }
                        .getOrNull()
        val previousTicks = previousCpuTicks
        val previousTime = previousElapsedNanos
        previousCpuTicks = ticks
        previousElapsedNanos = now
        val output = JSONObject().put("scope", "process").put("source", "/proc/self/stat")
        if (ticks == null || previousTicks == null || previousTime == null || now <= previousTime) {
            return output.put("available", false)
        }
        val elapsedSeconds = (now - previousTime).toDouble() / 1_000_000_000.0
        val cpuSeconds = (ticks - previousTicks).coerceAtLeast(0L).toDouble() / clockTicksPerSecond
        val capacity = Runtime.getRuntime().availableProcessors().coerceAtLeast(1)
        val percent = (cpuSeconds / elapsedSeconds * 100.0 / capacity).coerceIn(0.0, 100.0)
        return output.put("available", true).put("percent", percent)
    }

    private fun sampleGpu(): JSONObject {
        val candidates =
                listOf(
                        "/sys/class/kgsl/kgsl-3d0/gpu_busy_percentage",
                        "/sys/devices/platform/soc/3d00000.qcom,kgsl-3d0/kgsl/kgsl-3d0/gpu_busy_percentage",
                )
        for (path in candidates) {
            val value =
                    runCatching {
                                Regex("[0-9]+(?:\\.[0-9]+)?")
                                        .find(File(path).readText(Charsets.US_ASCII))
                                        ?.value
                                        ?.toDouble()
                            }
                            .getOrNull()
                            ?: continue
            return JSONObject()
                    .put("available", true)
                    .put("scope", "device")
                    .put("source", path)
                    .put("percent", value.coerceIn(0.0, 100.0))
        }
        return JSONObject()
                .put("available", false)
                .put("scope", "device")
                .put("reason", "GPU utilization sysfs is not readable by this application")
    }
}

private class Live2dView(
        private val context: Context,
        messenger: BinaryMessenger,
        viewId: Int,
        creationParams: Map<*, *>,
) : PlatformView, MethodChannel.MethodCallHandler, DefaultLifecycleObserver {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "talk2u/live2d_$viewId")
    private val modelPath = validateModelPath(creationParams["modelPath"] as? String)
    @Volatile private var backgroundColor =
            (creationParams["backgroundColor"] as? Number)?.toInt() ?: 0xffffffff.toInt()
    private val cues = loadCues(modelPath)
    private val textures = Live2dTextures(context)
    private val resourceUsageSampler = ResourceUsageSampler().also { it.sample() }
    private val container = FrameLayout(context)
    private val preparationExecutor =
            Executors.newSingleThreadExecutor { runnable ->
                Thread(runnable, "talk2u-live2d-prepare").apply {
                    priority = Thread.NORM_PRIORITY - 1
                }
            }
    private val lifecycleOwner = context as? LifecycleOwner
    @Volatile private var renderView: ManagedLive2dVulkanTextureView? = null
    @Volatile private var nativeHandle = 0L
    @Volatile private var disposed = false
    @Volatile private var retired = false
    @Volatile private var failed = false
    @Volatile private var lastStatus: String? = null
    @Volatile private var surfaceReady = false
    private var lifecycleResumed = lifecycleOwner?.lifecycle?.currentState
        ?.isAtLeast(Lifecycle.State.RESUMED) ?: true
    private var policyActive = creationParams["active"] != false
    private var reducedMotion = creationParams["reducedMotion"] == true
    private var highRefreshRate = creationParams["highRefreshRate"] != false

    init {
        channel.setMethodCallHandler(this)
        lifecycleOwner?.lifecycle?.addObserver(this)
        Live2dViewCoordinator.activate(this)
        preparationExecutor.execute(::prepareNativeRenderer)
    }

    override fun getView(): View = container

    override fun onResume(owner: LifecycleOwner) {
        lifecycleResumed = true
        applyRenderPolicy()
    }

    override fun onPause(owner: LifecycleOwner) {
        lifecycleResumed = false
        applyRenderPolicy()
    }

    private fun applyRenderPolicy() {
        val view = renderView ?: return
        val active = lifecycleResumed && policyActive && !disposed && !retired && !failed
        val handle = nativeHandle
        view.setHighRefreshRate(active && !reducedMotion && highRefreshRate)
        view.setContinuous(!reducedMotion)
        val reduced = reducedMotion
        view.queueEvent {
            if (handle > 0) runCatching {
                Live2dNativeBridge.nativeSetRenderPolicy(handle, active, reduced)
            }.onFailure { reportError(it, true) }
        }
        if (active) view.onResume() else view.onPause()
    }

    override fun onDestroy(owner: LifecycleOwner) {
        dispose()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setRenderPolicy" -> {
                policyActive = call.argument<Boolean>("active") == true
                reducedMotion = call.argument<Boolean>("reducedMotion") == true
                highRefreshRate = call.argument<Boolean>("highRefreshRate") ?: highRefreshRate
                applyRenderPolicy()
                result.success(null)
            }
            "setBackgroundColor" -> {
                // StandardMessageCodec delivers a Dart int as a Java Long on
                // Android; reading it as Int throws ClassCastException.
                val color = call.argument<Number>("value")?.toInt()
                if (color == null) {
                    result.error("invalid_background", "A background colour is required", null)
                    return
                }
                backgroundColor = color
                // The native clear colour is applied on the render thread, so
                // the JNI call must be queued there as well. enqueue() also
                // requests a frame, which matters under reduced motion where
                // the renderer is not continuously drawing.
                enqueue(result) { handle ->
                    Live2dNativeBridge.nativeSetBackgroundColor(handle, color)
                }
            }
            "setGaze" -> enqueue(result) { handle ->
                Live2dNativeBridge.nativeSetGaze(
                    handle,
                    (call.argument<Double>("x") ?: 0.0).toFloat(),
                    (call.argument<Double>("y") ?: 0.0).toFloat(),
                    call.argument<Boolean>("tracking") == true,
                )
            }
            "setAttention" -> enqueue(result) { handle ->
                val phase = when (call.argument<String>("phase")) {
                    "listening" -> 1
                    "thinking" -> 2
                    else -> 0
                }
                Live2dNativeBridge.nativeSetAttention(handle, phase)
            }
            "hitTest" -> {
                val x = call.argument<Double>("x") ?: 0.0
                val y = call.argument<Double>("y") ?: 0.0
                val handle = nativeHandle
                val view = renderView
                if (view == null || disposed || retired || failed || handle <= 0) result.success("")
                else view.queueEvent {
                    val area = runCatching { Live2dNativeBridge.nativeHitTest(handle, x.toFloat(), y.toFloat()) }.getOrDefault("")
                    mainHandler.post { result.success(area) }
                }
            }
            "setMouth" ->
                    enqueue(result) { handle ->
                        Live2dNativeBridge.nativeSetMouth(
                                handle,
                                (call.argument<Double>("value") ?: 0.0).toFloat(),
                        )
                    }
            "setSpeaking" ->
                    enqueue(result) { handle ->
                        Live2dNativeBridge.nativeSetSpeaking(
                                handle,
                                call.argument<Boolean>("value") == true,
                        )
                    }
            "motion" ->
                    enqueue(result) { handle ->
                        Live2dNativeBridge.nativeMotion(
                                handle,
                                call.argument<String>("group").orEmpty(),
                                call.argument<Int>("index") ?: 0,
                        )
                    }
            "expression" ->
                    enqueue(result) { handle ->
                        Live2dNativeBridge.nativeExpression(
                                handle,
                                call.argument<String>("name").orEmpty(),
                        )
                    }
            "perform" -> perform(call.argument<String>("cue").orEmpty(), result)
            "resetExpression" ->
                    enqueue(result) { handle -> Live2dNativeBridge.nativeResetExpression(handle) }
            "diagnostics" -> diagnostics(result)
            "getStatus" -> result.success(lastStatus)
            else -> result.notImplemented()
        }
    }

    private fun perform(name: String, result: MethodChannel.Result) {
        val cue = cues[name] ?: cues[canonicalCueName(name)]
        if (cue == null) {
            result.success(null)
            return
        }
        enqueue(result) { handle ->
            cue.group?.let { Live2dNativeBridge.nativeMotion(handle, it, cue.index) }
            cue.expression?.let { Live2dNativeBridge.nativeExpression(handle, it) }
        }
    }

    private fun enqueue(result: MethodChannel.Result, action: (Long) -> Unit) {
        val handle = nativeHandle
        val view = renderView
        if (disposed || retired || failed || handle <= 0 || view == null) {
            result.error("live2d_unavailable", "Cubism Native renderer is unavailable", null)
            return
        }
        view.queueEvent {
            runCatching { action(handle) }
                    .fold(
                            onSuccess = {
                                view.requestFrame()
                                mainHandler.post { result.success(null) }
                            },
                            onFailure = { error ->
                                reportError(error, true)
                                mainHandler.post {
                                    result.error(
                                            "live2d_native_operation_failed",
                                            error.message ?: error.javaClass.simpleName,
                                            null,
                                    )
                                }
                            },
                    )
        }
    }

    private fun diagnostics(result: MethodChannel.Result) {
        val handle = nativeHandle
        if (disposed || handle <= 0) {
            result.error("live2d_unavailable", "Cubism Native renderer is unavailable", null)
            return
        }
        runCatching { mergedDiagnostics(handle).toString() }
                .fold(
                        onSuccess = result::success,
                        onFailure = {
                            result.error(
                                    "live2d_diagnostics_failed",
                                    it.message ?: it.javaClass.simpleName,
                                    null,
                            )
                        },
                )
    }

    private fun mergedDiagnostics(handle: Long): JSONObject {
        val details = JSONObject(Live2dNativeBridge.nativeDiagnostics(handle))
        details.put("cueCoverage", org.json.JSONArray(cues.keys.toList()))
        val rendererDetails = details.getJSONObject("renderer")
        val platform =
                rendererDetails.optJSONObject("platform")
                        ?: JSONObject().also { rendererDetails.put("platform", it) }
        platform.put("nativeProbe", GpuBackendProbe.diagnostics())
        val resourceUsage = resourceUsageSampler.sample()
        val systemGpu = resourceUsage.getJSONObject("gpu")
        val glGpu = rendererDetails.optJSONObject("gpuTiming")
        val vulkanGpu = platform.optJSONObject("vulkanInterop")?.optJSONObject("gpuTiming")
        val rendererGpu =
                when {
                    glGpu?.optBoolean("available") == true -> glGpu
                    vulkanGpu?.optBoolean("available") == true -> vulkanGpu
                    else -> null
                }
        if (!systemGpu.optBoolean("available") && rendererGpu?.optBoolean("available") == true) {
            resourceUsage.put("gpu", rendererGpu)
        }
        details.put("resourceUsage", resourceUsage)
        return details
    }

    private fun reportReady(handle: Long) {
        runCatching { mergedDiagnostics(handle).toString() }
                .fold(
                        onSuccess = { status ->
                            lastStatus = status
                            mainHandler.post {
                                if (!disposed && !retired) {
                                    renderView?.alpha = 1f
                                    channel.invokeMethod("status", status)
                                }
                            }
                        },
                        onFailure = { reportError(it, true) },
                )
    }

    private fun reportError(error: Throwable, recoverable: Boolean) {
        Log.e("Talk2U.Live2D", "Cubism Native renderer failed", error)
        failed = true
        renderView?.onPause()
        val status =
                JSONObject()
                        .put("type", "error")
                        .put("message", error.message ?: error.javaClass.simpleName)
                        .put("failureCode", "cubism-native-renderer-failed")
                        .put("recoverable", recoverable)
                        .toString()
        lastStatus = status
        mainHandler.post { if (!disposed && !retired) channel.invokeMethod("status", status) }
    }

    override fun dispose() {
        if (disposed) return
        disposed = true
        Live2dViewCoordinator.release(this)
        lifecycleOwner?.lifecycle?.removeObserver(this)
        channel.setMethodCallHandler(null)
        destroyNativeRenderer(renderView)
        preparationExecutor.shutdownNow()
        renderView = null
        container.removeAllViews()
    }

    fun retireForReplacement() {
        if (disposed || retired) return
        retired = true
        channel.setMethodCallHandler(null)
        destroyNativeRenderer(renderView)
        preparationExecutor.shutdownNow()
        renderView = null
        container.removeAllViews()
    }

    private fun destroyNativeRenderer(view: ManagedLive2dVulkanTextureView?) {
        val handle = nativeHandle
        if (handle <= 0) return
        nativeHandle = 0
        surfaceReady = false
        if (view == null) {
            runCatching { Live2dNativeBridge.nativeDestroy(handle) }.onFailure {
                Log.w("Talk2U.Live2D", "Cubism session release failed", it)
            }
            return
        }
        Live2dViewCoordinator.beginRelease()
        view.shutdown {
            try {
                runCatching { Live2dNativeBridge.nativeDestroy(handle) }
                    .onFailure { Log.w("Talk2U.Live2D", "Cubism session release failed", it) }
            } finally {
                mainHandler.post { Live2dViewCoordinator.endRelease() }
            }
        }
    }

    private fun prepareNativeRenderer() {
        var handle = 0L
        runCatching {
                    handle =
                            Live2dNativeBridge.nativeCreate(
                                    context.assets,
                                    modelPath,
                                    resourceRoot(),
                                    backgroundColor,
                            )
                    check(handle > 0) { "Cubism Native session creation failed" }
                    Live2dNativeBridge.nativePrepare(handle)
                }
                .fold(
                        onSuccess = {
                            mainHandler.post {
                                if (disposed || retired) {
                                    Live2dNativeBridge.nativeDestroy(handle)
                                } else {
                                    nativeHandle = handle
                                    Live2dViewCoordinator.whenReleased {
                                        if (!disposed && !retired && nativeHandle == handle) attachGlView()
                                    }
                                }
                            }
                        },
                        onFailure = { error ->
                            if (handle > 0) Live2dNativeBridge.nativeDestroy(handle)
                            reportError(error, false)
                        },
                )
    }

    private fun attachGlView() {
        val view =
                ManagedLive2dVulkanTextureView(
                                context,
                                object : ManagedLive2dVulkanTextureView.Callbacks {
                                    override fun onSurfaceCreated(
                                            surface: Surface,
                                            width: Int,
                                            height: Int
                                    ) {
                                        val handle = nativeHandle
                                        if (disposed || handle <= 0) return
                                        runCatching {
                                            Live2dNativeBridge.nativeSurfaceCreated(
                                                    handle,
                                                    surface,
                                                    width,
                                                    height,
                                                    textures,
                                            )
                                        }
                                                .onSuccess {
                                                    surfaceReady = true
                                                    failed = false
                                                }
                                                .onFailure { reportError(it, true) }
                                    }

                                    override fun onSurfaceChanged(width: Int, height: Int) {
                                        val handle = nativeHandle
                                        if (disposed || failed || handle <= 0) return
                                        runCatching {
                                            Live2dNativeBridge.nativeSurfaceChanged(
                                                    handle,
                                                    width,
                                                    height,
                                                    textures,
                                            )
                                        }
                                                .onFailure { reportError(it, true) }
                                    }

                                    override fun onSurfaceDestroyed() {
                                        surfaceReady = false
                                        val handle = nativeHandle
                                        if (handle <= 0) return
                                        runCatching {
                                            Live2dNativeBridge.nativeSurfaceDestroyed(handle)
                                        }
                                                .onFailure { reportError(it, true) }
                                    }

                                    override fun onDrawFrame(): Boolean {
                                        val handle = nativeHandle
                                        if (disposed || failed || !surfaceReady || handle <= 0)
                                                return false
                                        return runCatching {
                                            val frame = Live2dNativeBridge.nativeDrawFrame(handle)
                                            if (frame == 1) reportReady(handle)
                                            frame < 0
                                        }.getOrElse { reportError(it, true); false }
                                    }

                                    override fun onDetached() {
                                        // Detaching a hybrid PlatformView does not necessarily
                                        // destroy
                                        // its SurfaceTexture. onSurfaceDestroyed is the only event
                                        // that invalidates the native EGL/Vulkan target.
                                    }
                                },
                        )
                        .apply { alpha = 0f }
        renderView = view
        applyRenderPolicy()
        container.addView(
                view,
                FrameLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT,
                ),
        )
    }

    private fun resourceRoot(): String {
        if (modelPath.startsWith("asset:///")) return ""
        val directory = File(modelPath).parentFile!!
        val imports = File(context.filesDir, "live2d_models").canonicalFile
        // Each immediate child holds one extracted archive. Models may reference
        // shared textures or motions elsewhere inside that same archive.
        return generateSequence(directory) { it.parentFile }
            .firstOrNull { it.parentFile == imports }?.path ?: directory.path
    }

    private fun validateModelPath(value: String?): String {
        require(!value.isNullOrBlank()) { "Live2D model path is empty" }
        if (value.startsWith("asset:///")) {
            val relative = value.removePrefix("asset:///").replace('\\', '/')
            require(relative.endsWith(".model3.json", true)) {
                "Live2D asset must be a model3.json file"
            }
            require(relative.split('/').none { it == ".." }) { "Live2D asset path is unsafe" }
            return "asset:///$relative"
        }
        val uri = Uri.parse(value)
        val rawPath = if (uri.scheme.equals("file", true)) uri.path else value
        val modelFile = File(requireNotNull(rawPath)).canonicalFile
        val dataRoot = File(context.applicationInfo.dataDir).canonicalFile
        require(modelFile.isFile && modelFile.name.endsWith(".model3.json", true)) {
            "Live2D model3.json file is missing"
        }
        require(modelFile.path.startsWith(dataRoot.path + File.separator)) {
            "Live2D model must be stored in the application private directory"
        }
        return modelFile.path
    }

    private fun canonicalCueName(name: String): String =
            when (name) {
                "happySoft", "excited" -> "happy"
                "sadSoft", "sigh" -> "sad"
                "angrySoft" -> "angry"
                "surpriseSoft" -> "surprise"
                "shySoft" -> "shy"
                "thinkingSoft" -> "thinking"
                "listening" -> "nod"
                "calm" -> "neutral"
                else -> name
            }

    private fun loadCues(path: String): Map<String, Live2dCue> {
        val raw =
                runCatching {
                            if (path.startsWith("asset:///")) {
                                val relative = path.removePrefix("asset:///")
                                val directory = relative.substringBeforeLast('/', "")
                                context.assets
                                        .open("flutter_assets/$directory/talk2u.avatar.json")
                                        .bufferedReader(Charsets.UTF_8)
                                        .use { it.readText() }
                            } else {
                                File(File(path).parentFile, "talk2u.avatar.json")
                                        .readText(Charsets.UTF_8)
                            }
                        }
                        .getOrNull()
                        ?: return fallbackCues(path)
        val root = runCatching { JSONObject(raw) }.getOrNull() ?: return fallbackCues(path)
        val definitions = root.optJSONObject("cues") ?: return fallbackCues(path)
        val output = LinkedHashMap<String, Live2dCue>()
        for (name in definitions.keys()) {
            val cue = definitions.optJSONObject(name) ?: continue
            val motion = cue.optJSONObject("motion")
            val group =
                    motion?.optString("group")?.takeIf { it.isNotEmpty() || motion.has("group") }
            val index = motion?.optInt("index", 0) ?: 0
            val expression = cue.optString("expression").takeIf(String::isNotBlank)
            if (group != null || expression != null) {
                output[name] = Live2dCue(group, index, expression)
            }
        }
        for ((name, cue) in fallbackCues(path)) {
            output.putIfAbsent(name, cue)
        }
        return output
    }

    /**
     * Imported models rarely ship Talk2U cue metadata yet. Rather than leaving the avatar frozen,
     * map the neutral/talking/nod states onto the motions that actually exist in the model.
     * Emotion-specific poses are never invented here: an unknown motion would be a lie about what
     * the model does, so only structural states are mapped.
     */
    private fun fallbackCues(path: String): Map<String, Live2dCue> {
        val raw =
                runCatching {
                            if (path.startsWith("asset:///")) {
                                context.assets
                                        .open("flutter_assets/${path.removePrefix("asset:///")}")
                                        .bufferedReader(Charsets.UTF_8)
                                        .use { it.readText() }
                            } else {
                                File(path).readText(Charsets.UTF_8)
                            }
                        }
                        .getOrNull()
        val model = raw?.let { runCatching { JSONObject(it) }.getOrNull() } ?: return emptyMap()
        val motions =
                model.optJSONObject("FileReferences")?.optJSONObject("Motions") ?: return emptyMap()
        val groups =
                motions.keys()
                        .asSequence()
                        .filter { (motions.optJSONArray(it)?.length() ?: 0) > 0 }
                        .toList()
        if (groups.isEmpty()) return emptyMap()
        val idle = groups.firstOrNull { it == "Idle" } ?: groups.first()
        val expressive = groups.firstOrNull { it != "Idle" } ?: idle
        val expressiveCount = motions.optJSONArray(expressive)?.length() ?: 0
        val output = LinkedHashMap<String, Live2dCue>()
        output["neutral"] = Live2dCue(idle, 0, null)
        output["talking"] = Live2dCue(expressive, 0, null)
        output["talkingSoft"] = Live2dCue(expressive, 0, null)
        output["thinking"] = Live2dCue(expressive, 0, null)
        output["thinkingSoft"] = Live2dCue(expressive, 0, null)
        output["emphasis"] = Live2dCue(expressive, 0, null)
        output["nod"] = Live2dCue(expressive, if (expressiveCount > 1) 1 else 0, null)
        output["listening"] = output.getValue("nod")
        return output
    }
}
