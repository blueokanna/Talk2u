package com.blue.talk2u

import android.app.ActivityManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.opengl.GLES20
import android.opengl.GLUtils
import androidx.annotation.Keep
import java.io.File

/** Called on the render thread while the destination GL texture is bound. */
internal class Live2dTextures(context: Context, private val maxTextureEdge: Int = 4096) {
    private val assets = context.assets
    private val lowMemory = context.getSystemService(ActivityManager::class.java).let {
        it.isLowRamDevice || it.memoryClass < 192
    }

    @Keep
    fun upload(path: String, bundled: Boolean, gpuLimit: Int, shortEdge: Int): Long {
        // The bundled Mao atlas also fits a 1440p phone at half resolution.
        // Imported models can pack facial details differently in their atlases.
        val compact = lowMemory || shortEdge <= 1080 || (bundled && shortEdge <= 1440)
        val limit = minOf(gpuLimit, maxTextureEdge, if (compact) 2048 else 4096)
        val bitmap = decode(path, bundled, limit)
        try {
            GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, bitmap, GLES20.GL_UNSIGNED_BYTE, 0)
            return bitmap.width.toLong() * bitmap.height * 4
        } finally {
            bitmap.recycle()
        }
    }

    internal fun decode(path: String, bundled: Boolean, limit: Int): Bitmap {
        require(limit > 0) { "Missing GL texture size limit" }
        fun open() = if (bundled) assets.open(path) else File(path).inputStream()
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        open().use { BitmapFactory.decodeStream(it, null, options) }
        require(options.outMimeType == "image/png" && options.outWidth in 1..4096 && options.outHeight in 1..4096) {
            "Invalid Live2D PNG: $path"
        }
        val edge = maxOf(options.outWidth, options.outHeight)
        var sample = 1
        while ((edge + sample - 1) / sample > limit) sample *= 2
        options.inJustDecodeBounds = false
        options.inSampleSize = sample
        options.inPreferredConfig = Bitmap.Config.ARGB_8888
        return open().use { BitmapFactory.decodeStream(it, null, options) }
            ?: error("Unable to decode Live2D PNG: $path")
    }
}
