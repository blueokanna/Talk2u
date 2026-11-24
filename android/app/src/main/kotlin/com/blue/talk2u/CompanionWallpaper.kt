package com.blue.talk2u

import android.app.Activity
import android.app.WallpaperManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.service.wallpaper.WallpaperService
import android.util.AtomicFile
import android.util.Log
import android.view.MotionEvent
import android.view.SurfaceHolder
import android.view.Display
import java.io.File

class CompanionWallpaper : WallpaperService() {
    companion object {
        private const val mao = "asset:///model/Live2d/mao/runtime/mao_pro.model3.json"
        private const val deepSeek = "asset:///model/Live2d/deepseek/deepseek_l2d/deepseek.model3.json"
        private fun selection(context: Context) = AtomicFile(File(context.filesDir, "wallpaper-model"))

        private fun resourceRoot(context: Context, path: String): String {
            if (path == mao || path == deepSeek) return ""
            val model = File(path).canonicalFile
            val imports = File(context.filesDir, "live2d_models").canonicalFile
            require(model.isFile && model.name.endsWith(".model3.json") && model.toPath().startsWith(imports.toPath()))
            return generateSequence(model.parentFile) { it.parentFile }.first { it.parentFile == imports }.path
        }

        fun preview(activity: Activity, path: String) {
            resourceRoot(activity, path)
            val intent = Intent(WallpaperManager.ACTION_CHANGE_LIVE_WALLPAPER).putExtra(
                WallpaperManager.EXTRA_LIVE_WALLPAPER_COMPONENT, ComponentName(activity, CompanionWallpaper::class.java))
            val file = selection(activity)
            val stream = file.startWrite()
            try { stream.write(path.toByteArray()); file.finishWrite(stream) }
            catch (e: Exception) { file.failWrite(stream); throw e }
            activity.startActivity(intent)
        }
    }

    private val renderThread = HandlerThread("companion-wallpaper").apply { start() }
    private val render = Handler(renderThread.looper)
    private var owner: AvatarEngine? = null
    override fun onCreateEngine(): Engine = AvatarEngine()
    override fun onDestroy() { renderThread.quitSafely(); super.onDestroy() }

    private inner class AvatarEngine : Engine() {
        private var handle = 0L
        private var target: SurfaceHolder? = null
        private var width = 0
        private var height = 0
        private var showing = false
        private val textures = Live2dTextures(this@CompanionWallpaper, 2048)
        private val targetDisplay by lazy {
            if (Build.VERSION.SDK_INT >= 30) displayContext?.display
            else getSystemService(DisplayManager::class.java).getDisplay(Display.DEFAULT_DISPLAY)
        }
        private var nextFrameNs = 0L
        private var refreshCheckNs = 0L
        private var periodNs = 16_666_667L
        private val frame = object : Runnable {
            override fun run() {
                if (handle == 0L || owner !== this@AvatarEngine) return
                try {
                    Live2dNativeBridge.nativeDrawFrame(handle)
                    // The system preview can withhold app vsync callbacks from the
                    // wallpaper process. Its Vulkan FIFO swapchain still obeys vsync.
                    val now = System.nanoTime()
                    if (now >= refreshCheckNs) {
                        val hz = targetDisplay?.refreshRate?.takeIf { it.isFinite() && it > 0 } ?: 60f
                        periodNs = (1_000_000_000.0 / hz).toLong()
                        refreshCheckNs = now + 1_000_000_000L
                    }
                    nextFrameNs = maxOf(nextFrameNs + periodNs, now)
                    render.postDelayed(this, (nextFrameNs - now + 999_999L) / 1_000_000L)
                } catch (e: RuntimeException) { Log.w("Talk2UWallpaper", "Frame failed", e); release() }
            }
        }

        override fun onCreate(holder: SurfaceHolder) { super.onCreate(holder); setTouchEventsEnabled(true) }
        override fun onSurfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
            super.onSurfaceChanged(holder, format, width, height)
            render.post { release(); target = holder; this.width = width; this.height = height; attach() }
        }
        override fun onVisibilityChanged(visible: Boolean) { render.post { showing = visible; if (visible) attach() else release() } }
        override fun onTouchEvent(event: MotionEvent) {
            if (event.actionMasked != MotionEvent.ACTION_DOWN) return
            val x = event.x; val y = event.y
            render.post { if (handle != 0L) Live2dNativeBridge.nativeSetGaze(handle, 2*x/width-1, 1-2*y/height, true) }
        }
        override fun onSurfaceDestroyed(holder: SurfaceHolder) { render.post { target = null; release() }; super.onSurfaceDestroyed(holder) }
        override fun onDestroy() { render.post { showing = false; target = null; release() }; super.onDestroy() }

        private fun attach() {
            val surface = target?.surface ?: return
            if (!showing || handle != 0L || !surface.isValid || width <= 0 || height <= 0) return
            owner?.release()
            owner = this
            try {
                val path = runCatching { selection(this@CompanionWallpaper).readFully().decodeToString() }
                    .getOrDefault(mao).takeIf { runCatching { resourceRoot(this@CompanionWallpaper, it) }.isSuccess } ?: mao
                handle = Live2dNativeBridge.nativeCreate(assets, path, resourceRoot(this@CompanionWallpaper, path), 0xff202934.toInt())
                Live2dNativeBridge.nativePrepare(handle)
                Live2dNativeBridge.nativeSurfaceCreated(handle, surface, width, height, textures)
                nextFrameNs = System.nanoTime()
                refreshCheckNs = 0L
                frame.run()
            } catch (e: RuntimeException) { Log.w("Talk2UWallpaper", "Surface setup failed", e); release() }
        }
        private fun release() {
            render.removeCallbacks(frame)
            if (handle != 0L) Live2dNativeBridge.nativeDestroy(handle)
            handle = 0L
            if (owner === this) owner = null
        }
    }
}
