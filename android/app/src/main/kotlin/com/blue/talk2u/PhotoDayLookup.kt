package com.blue.talk2u

import android.Manifest.permission.*
import android.app.Activity
import android.content.ContentUris
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.os.Build
import android.os.CancellationSignal
import android.provider.MediaStore
import android.util.Size
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.label.ImageLabeling
import com.google.mlkit.vision.label.defaults.ImageLabelerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.time.LocalDate
import java.time.ZoneId
import java.io.IOException
import java.util.concurrent.ExecutionException
import com.google.mlkit.common.MlKitException
import java.util.concurrent.Executors

/** Summarize dated MediaStore images with the bundled offline classifier. Only aggregate counts cross the channel. */
internal class PhotoDayLookup(private val activity: Activity, messenger: BinaryMessenger) {
    companion object { const val REQUEST = 4312 }
    private val channel = MethodChannel(messenger, "talk2u/photo_day")
    private val worker = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var activeRead: CancellationSignal? = null
    private var day = LocalDate.now()
    private var waitingForPermission = false
    private val readImages get() = if (Build.VERSION.SDK_INT >= 33) READ_MEDIA_IMAGES else READ_EXTERNAL_STORAGE
    private fun granted(permission: String) = activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
    private fun limited() = Build.VERSION.SDK_INT >= 34 && granted(READ_MEDIA_VISUAL_USER_SELECTED) && !granted(readImages)

    init {
        channel.setMethodCallHandler { call, reply ->
            when (call.method) {
                "cancel" -> { cancel(); reply.success(null) }
                "summarize" -> {
                    val daysAgo = call.argument<Int>("daysAgo")
                    if (daysAgo == null) reply.error("invalid_date", null, null)
                    else if (pending != null || waitingForPermission) reply.error("busy", null, null)
                    else {
                        day = LocalDate.now().minusDays(daysAgo.toLong())
                        pending = reply
                        if (granted(readImages) || limited()) analyze()
                        else {
                            waitingForPermission = true
                            val permissions = if (Build.VERSION.SDK_INT >= 34) arrayOf(readImages, READ_MEDIA_VISUAL_USER_SELECTED) else arrayOf(readImages)
                            try { activity.requestPermissions(permissions, REQUEST) }
                            catch (e: RuntimeException) { waitingForPermission = false; finish(null, "permission") }
                        }
                    }
                }
                else -> reply.notImplemented()
            }
        }
    }

    fun permissionResult() {
        waitingForPermission = false
        if (pending == null) return
        if (granted(readImages) || limited()) analyze() else finish(null, "permission")
    }

    private fun finish(value: Any?, error: String?) {
        val reply = pending ?: return
        pending = null
        if (error == null) reply.success(value) else reply.error(error, null, null)
    }

    private fun cancel() {
        activeRead?.cancel()
        activeRead = null
        finish(null, "cancelled")
    }
    fun close() { cancel(); channel.setMethodCallHandler(null); worker.shutdown() }

    private fun analyze() {
        val signal = CancellationSignal()
        activeRead = signal
        val date = day
        val partial = limited()
        worker.execute {
            val outcome = runCatching { summarize(date, partial, signal) }
            activity.runOnUiThread {
                if (activeRead === signal) {
                    activeRead = null
                    outcome.fold({ finish(it, null) }, { finish(null, if (it is SecurityException) "permission" else "read_failed") })
                }
            }
        }
    }

    private fun summarize(date: LocalDate, partial: Boolean, signal: CancellationSignal): Map<String, Any> {
        val zone = ZoneId.systemDefault()
        val start = date.atStartOfDay(zone).toInstant().toEpochMilli()
        val end = date.plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()
        val images = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val taken = MediaStore.Images.Media.DATE_TAKEN
        val resolver = activity.contentResolver
        val counts = mutableMapOf<String, Int>()
        var analyzed = 0
        val cursor = resolver.query(images, arrayOf(MediaStore.Images.Media._ID),
            "$taken >= ? AND $taken < ?", arrayOf("$start", "$end"), null, signal)
        val total = requireNotNull(cursor).use { rows ->
            if (!rows.moveToFirst()) return@use 0
            val options = ImageLabelerOptions.Builder().setConfidenceThreshold(0.80f).build()
            ImageLabeling.getClient(options).use { classifier ->
                do {
                    signal.throwIfCanceled()
                    // A gallery item can disappear between the query and the thumbnail read.
                    val bitmap = try { thumbnail(rows.getLong(0), signal) } catch (_: IOException) { null }
                    if (bitmap != null) try {
                        signal.throwIfCanceled()
                        val labels = try {
                            Tasks.await(classifier.process(InputImage.fromBitmap(bitmap, 0)))
                        } catch (error: ExecutionException) {
                            if ((error.cause as? MlKitException)?.errorCode == MlKitException.INVALID_ARGUMENT) continue
                            throw error
                        }
                        labels.sortedByDescending { it.confidence }.take(3).map { it.text }.distinct()
                            .forEach { counts[it] = (counts[it] ?: 0) + 1 }
                        analyzed++
                    } finally { bitmap.recycle() }
                } while (rows.moveToNext())
            }
            rows.count
        }
        return mapOf("date" to date.toString(), "partial" to partial, "total" to total, "analyzed" to analyzed,
            "labels" to counts.entries.sortedByDescending { it.value }.take(6).associate { it.key to it.value })
    }

    @Suppress("DEPRECATION")
    private fun thumbnail(id: Long, signal: CancellationSignal): Bitmap? {
        val resolver = activity.contentResolver
        return if (Build.VERSION.SDK_INT >= 29) resolver.loadThumbnail(ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id), Size(384, 384), signal)
        else MediaStore.Images.Thumbnails.getThumbnail(resolver, id, MediaStore.Images.Thumbnails.MINI_KIND, null)
    }
}
