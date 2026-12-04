package com.blue.talk2u

import android.app.Activity
import android.app.SearchManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.MediaStore
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.Executors

/** An Android document grant is needed only during import. The recording,
 * tags and animation envelope become visible together on one directory rename. */
internal class RecordingLibrary(private val activity: Activity, messenger: BinaryMessenger) {
    companion object { const val REQUEST = 4210 }
    private val channel = MethodChannel(messenger, "talk2u/recordings")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val root = File(activity.filesDir, "music-library")
    private val idPattern = Regex("[0-9a-f]{64}")
    private var picker: MethodChannel.Result? = null
    private val pending = mutableSetOf<MethodChannel.Result>()
    @Volatile private var closed = false

    init {
        worker.execute {
            val orphanedBefore = System.currentTimeMillis() - 86_400_000L
            root.listFiles()?.filter { it.name.startsWith(".import-") && it.lastModified() < orphanedBefore }
                ?.forEach { it.deleteRecursively() }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "list" -> background(result) { root.listFiles().orEmpty().filter { idPattern.matches(it.name) }.map { metadata(it) }.sortedBy { it["title"] } }
                "import" -> {
                    if (picker != null) result.error("busy", null, null) else try {
                        picker = result
                        activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply { type = "audio/*"; addCategory(Intent.CATEGORY_OPENABLE) }, REQUEST)
                    } catch (e: RuntimeException) { picker = null; result.error("picker", e.message, null) }
                }
                "source", "remove" -> background(result) {
                    val id = call.argument<String>("id").orEmpty()
                    require(idPattern.matches(id))
                    val folder = File(root, id)
                    if (call.method == "remove") { check(folder.deleteRecursively()); null } else {
                        val envelope = File(folder, "envelope")
                        require(envelope.length() in 1..(MusicEnvelope.MAX_US / MusicEnvelope.WINDOW_US))
                        val audio = File(folder, "audio")
                        require(audio.isFile)
                        mapOf("path" to audio.absolutePath, "envelope" to envelope.readBytes())
                    }
                }
                "openTrack" -> {
                    val uri = Uri.parse(call.argument<String>("url").orEmpty())
                    if (uri.scheme != "https" || uri.host !in setOf("music.apple.com", "music.163.com")) result.error("invalid_track", null, null)
                    else try {
                        activity.startActivity(Intent(Intent.ACTION_VIEW, uri))
                        result.success(null)
                    } catch (e: RuntimeException) { result.error("music_app_unavailable", e.message, null) }
                }
                "openMusic" -> {
                    val query = call.argument<String>("query").orEmpty().trim().take(240)
                    try {
                        val search = Intent(MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH).apply {
                            putExtra(SearchManager.QUERY, query)
                            val title = call.argument<String>("title").orEmpty()
                            val artist = call.argument<String>("artist").orEmpty()
                            if (title.isNotEmpty()) putExtra(MediaStore.EXTRA_MEDIA_TITLE, title)
                            if (artist.isNotEmpty()) putExtra(MediaStore.EXTRA_MEDIA_ARTIST, artist)
                            putExtra(MediaStore.EXTRA_MEDIA_FOCUS, if (title.isEmpty()) MediaStore.Audio.Artists.ENTRY_CONTENT_TYPE else MediaStore.Audio.Media.ENTRY_CONTENT_TYPE)
                        }
                        try { activity.startActivity(search) } catch (_: ActivityNotFoundException) {
                            val site = Uri.parse("https://music.apple.com/search").buildUpon().appendQueryParameter("term", query).build()
                            activity.startActivity(Intent(Intent.ACTION_VIEW, site))
                        }
                        result.success(null)
                    } catch (e: RuntimeException) { result.error("music_app_unavailable", e.message, null) }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun picked(code: Int, data: Intent?) {
        val result = picker ?: return
        picker = null
        val uri = data?.data
        if (code != Activity.RESULT_OK || uri == null) result.success(null) else background(result) { import(uri) }
    }

    private fun background(result: MethodChannel.Result, action: () -> Any?) {
        pending.add(result)
        worker.execute {
            val outcome = runCatching(action)
            main.post {
                if (pending.remove(result)) outcome.fold(result::success) { result.error("recording_failed", it.message, null) }
            }
        }
    }

    private fun metadata(dir: File): Map<String, String> {
        val info = JSONObject(File(dir, "tags.json").readText())
        return mapOf("id" to dir.name, "title" to info.getString("title"), "artist" to info.optString("artist"))
    }

    private fun import(uri: Uri): Map<String, String> {
        require(uri.scheme == "content")
        val temp = File(root, ".import-${UUID.randomUUID()}")
        check(temp.mkdirs())
        try {
            val audio = File(temp, "audio")
            val digest = MessageDigest.getInstance("SHA-256")
            val resolver = activity.contentResolver
            requireNotNull(resolver.openInputStream(uri)).use { input -> audio.outputStream().use { output ->
                val buf = ByteArray(64 * 1024)
                var total = 0L
                while (true) {
                    check(!closed)
                    val count = input.read(buf)
                    if (count < 0) break
                    total += count
                    require(total <= 128L * 1024 * 1024) { "Recording exceeds 128 MiB" }
                    digest.update(buf, 0, count)
                    output.write(buf, 0, count)
                }
            } }
            val id = digest.digest().joinToString("") { "%02x".format(it) }
            val target = File(root, id)
            if (target.isDirectory) return metadata(target)
            val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }.orEmpty().substringBeforeLast('.')
            val tags = MediaMetadataRetriever()
            try {
                tags.setDataSource(audio.absolutePath)
                val title = tags.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE)?.takeIf { it.isNotBlank() } ?: name.substringAfter(" - ")
                val artist = tags.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST)?.takeIf { it.isNotBlank() } ?: name.substringBefore(" - ", "")
                require(title.isNotBlank()) { "Missing song title" }
                File(temp, "tags.json").writeText(JSONObject().put("title", title.trim().take(200)).put("artist", artist.trim().take(200)).toString())
            } finally { tags.release() }
            File(temp, "envelope").writeBytes(decodeEnvelope(audio))
            check(!closed && temp.renameTo(target))
            return metadata(target)
        } finally { temp.deleteRecursively() }
    }

    private fun decodeEnvelope(audio: File): ByteArray {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(audio.absolutePath)
            val track = (0 until extractor.trackCount).first { extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            if (format.containsKey(MediaFormat.KEY_DURATION)) require(format.getLong(MediaFormat.KEY_DURATION) <= MusicEnvelope.MAX_US) { "Recording exceeds 20 minutes" }
            val mime = requireNotNull(format.getString(MediaFormat.KEY_MIME))
            val decoder = MediaCodec.createDecoderByType(mime)
            try {
                decoder.configure(format, null, null, 0)
                decoder.start()
                val envelope = MusicEnvelope()
                var inputEnded = false
                val info = MediaCodec.BufferInfo()
                var lastProgress = SystemClock.elapsedRealtime()
                while (!closed) {
                    check(SystemClock.elapsedRealtime() - lastProgress < 15_000) { "Audio decoder stalled" }
                    if (!inputEnded) {
                        val index = decoder.dequeueInputBuffer(5_000)
                        if (index >= 0) {
                            val buf = requireNotNull(decoder.getInputBuffer(index))
                            val n = extractor.readSampleData(buf, 0)
                            inputEnded = n < 0
                            decoder.queueInputBuffer(index, 0, maxOf(n, 0), maxOf(0L, extractor.sampleTime), if (inputEnded) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                            if (!inputEnded) extractor.advance()
                        }
                    }
                    val output = decoder.dequeueOutputBuffer(info, 5_000)
                    if (output < 0) continue
                    try {
                        if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                            val pcm = requireNotNull(decoder.getOutputBuffer(output))
                            val f = decoder.getOutputFormat(output)
                            val encoding = if (f.containsKey(MediaFormat.KEY_PCM_ENCODING)) f.getInteger(MediaFormat.KEY_PCM_ENCODING) else AudioFormat.ENCODING_PCM_16BIT
                            require(encoding == AudioFormat.ENCODING_PCM_16BIT || encoding == AudioFormat.ENCODING_PCM_FLOAT)
                            pcm.position(info.offset); pcm.limit(info.offset + info.size)
                            envelope.append(pcm, info.presentationTimeUs, f.getInteger(MediaFormat.KEY_SAMPLE_RATE), f.getInteger(MediaFormat.KEY_CHANNEL_COUNT), encoding == AudioFormat.ENCODING_PCM_FLOAT)
                            lastProgress = SystemClock.elapsedRealtime()
                        }
                    } finally { decoder.releaseOutputBuffer(output, false) }
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return envelope.finish()
                }
                error("Import cancelled")
            } finally { decoder.release() }
        } finally { extractor.release() }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        picker?.error("closed", null, null)
        picker = null
        pending.forEach { it.error("closed", null, null) }
        pending.clear()
        worker.shutdownNow()
    }
}
