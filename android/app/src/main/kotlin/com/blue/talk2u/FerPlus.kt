package com.blue.talk2u

import android.content.Context
import android.graphics.Rect
import android.media.Image
import android.os.Build
import androidx.annotation.Keep
import java.io.File
import java.security.MessageDigest

@Keep
internal object FerPlus {
    const val bytes = 35040571L
    private const val digest = "a2a2ba6a335a3b29c21acb6272f962bd3d47f84952aaffa03b60986e04efa61c"
    fun file(context: Context) = File(context.filesDir, "ferplus/emotion-ferplus-8.onnx")
    external fun open(model: String, directory: String, htp: Boolean): Long
    external fun predict(handle: Long, pixels: FloatArray): FloatArray
    external fun close(handle: Long)

    fun verifiedFile(context: Context): File {
        val file = file(context)
        require(file.length() == bytes)
        val hash = MessageDigest.getInstance("SHA-256")
        file.inputStream().buffered().use { input ->
            val buffer = ByteArray(65536)
            var count = input.read(buffer)
            while (count >= 0) {
                hash.update(buffer, 0, count)
                count = input.read(buffer)
            }
        }
        require(hash.digest().joinToString("") { "%02x".format(it) } == digest) { "FER+ checksum mismatch" }
        return file
    }

    // Called on the analyzer's worker. A session is owned by one camera generation.
    fun load(context: Context): Long {
        val file = verifiedFile(context)
        val htp = Build.VERSION.SDK_INT >= 31 && (Build.SOC_MANUFACTURER.equals("Qualcomm", true) || Chipset.normalize(Build.SOC_MODEL).isNotEmpty())
        if (htp) check(QnnRuntime.prepare(context).ready) { "QNN HTP unavailable" }
        System.loadLibrary("moss")
        return open(file.absolutePath, context.applicationInfo.nativeLibraryDir, htp)
    }

    fun sample(image: Image, box: Rect, rotation: Int, pixels: FloatArray) {
        val w = image.width; val h = image.height
        val plane = image.planes[0]; val data = plane.buffer
        for (row in 0 until 64) for (col in 0 until 64) {
            val u = box.left + (2 * col + 1) * box.width() / 128
            val v = box.top + (2 * row + 1) * box.height() / 128
            val x = when (rotation) { 90 -> v; 180 -> w-1-u; 270 -> w-1-v; else -> u }.coerceIn(0,w-1)
            val y = when (rotation) { 90 -> h-1-u; 180 -> h-1-v; 270 -> u; else -> v }.coerceIn(0,h-1)
            pixels[row*64+col] = (data.get(data.position()+y*plane.rowStride+x*plane.pixelStride).toInt() and 255).toFloat()
        }
    }
}
