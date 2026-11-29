package com.kurandakimesaj.app

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors

/**
 * Video Edit "Kırp": videoyu YENİDEN KODLAMADAN keser (MediaExtractor →
 * MediaMuxer). Kesim anahtar kareden başlar: gerçek başlangıç istenenden
 * birkaç yüz ms önce olabilir — `actualStartMs` döner, arayüz gösterir.
 * Çıktı `cacheDir/trim_<ms>.mp4` (MealVideoStore'un sildiği kök).
 * iOS karşılığı: AppDelegate.swift `VideoTrimChannel`.
 */
class VideoTrimChannel(private val ctx: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        // trim: aralık kes (tüm izler). extract: tüm süre, yalnız "video" ya da
        // "audio" izleri (Video Edit "ses ayırma").
        val path = call.argument<String>("path")
        val keep: String
        val startMs: Long?
        val endMs: Long?
        when (call.method) {
            "trim" -> {
                keep = "all"
                startMs = call.argument<Number>("startMs")?.toLong()
                endMs = call.argument<Number>("endMs")?.toLong()
            }
            "extract" -> {
                keep = call.argument<String>("keep") ?: ""
                startMs = 0
                endMs = Long.MAX_VALUE / 1000
            }
            else -> return result.notImplemented()
        }
        if (path == null || startMs == null || endMs == null || startMs < 0 ||
            endMs <= startMs || keep !in setOf("all", "video", "audio") ||
            !File(path).canRead()
        ) {
            return result.error("trim_args", "Geçersiz kesme isteği", null)
        }
        worker.execute {
            val out = File(ctx.cacheDir, "trim_${System.currentTimeMillis()}.mp4")
            try {
                val r = trim(path, startMs * 1000, endMs * 1000, out, keep)
                main.post { result.success(r) }
            } catch (e: NoTrackException) {
                out.delete()
                main.post { result.error("no_track", e.message, null) }
            } catch (e: Exception) {
                out.delete()
                main.post { result.error("trim_failed", e.message ?: "Kesme başarısız", null) }
            }
        }
    }

    private class NoTrackException(msg: String) : Exception(msg)

    private fun trim(
        path: String,
        startUs: Long,
        endUs: Long,
        out: File,
        keep: String,
    ): Map<String, Any> {
        val extractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        var started = false
        try {
            extractor.setDataSource(path)
            muxer = MediaMuxer(out.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            if (keep != "audio") muxer.setOrientationHint(rotation(path))

            val tracks = HashMap<Int, Int>() // extractor izi → muxer izi
            var videoTrack = -1
            var maxSize = 8 shl 20 // 4K anahtar kare 1 MB'ı aşabilir
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: continue
                val isVideo = mime.startsWith("video/")
                val isAudio = mime.startsWith("audio/")
                if (!isVideo && !isAudio) continue
                if (keep == "video" && !isVideo || keep == "audio" && !isAudio) continue
                tracks[i] = muxer.addTrack(f)
                if (mime.startsWith("video/") && videoTrack < 0) videoTrack = i
                if (f.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                    maxSize = maxOf(maxSize, f.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE))
                }
            }
            if (tracks.isEmpty()) throw NoTrackException("Videoda bu türde iz yok")

            // 1) Gerçek başlangıç = istenen andan önceki anahtar kare.
            val actualStart: Long
            if (videoTrack >= 0) {
                extractor.selectTrack(videoTrack)
                extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                actualStart = extractor.sampleTime.coerceAtLeast(0)
                extractor.unselectTrack(videoTrack)
            } else {
                actualStart = startUs
            }
            // 2) Tüm izler o kareye.
            for (i in tracks.keys) extractor.selectTrack(i)
            // PREVIOUS_SYNC: video tam actualStart anahtar karesinden başlasın
            // (CLOSEST bir sonraki kareye kayıp sesle görüntüyü ayırabilirdi).
            extractor.seekTo(actualStart, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

            muxer.start()
            started = true
            val buf = ByteBuffer.allocate(maxSize)
            val info = MediaCodec.BufferInfo()
            val open = HashSet(tracks.keys)
            var lastUs = 0L
            while (open.isNotEmpty()) {
                val track = extractor.sampleTrackIndex
                if (track < 0) break
                val t = extractor.sampleTime
                if (t >= endUs) {
                    extractor.unselectTrack(track)
                    open.remove(track)
                    continue
                }
                // Anahtar kareden önceki ses örnekleri atılır (eksi zaman damgası).
                if (t >= actualStart) {
                    info.offset = 0
                    info.size = extractor.readSampleData(buf, 0)
                    if (info.size < 0) break
                    info.presentationTimeUs = t - actualStart
                    info.flags =
                        if (extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) {
                            MediaCodec.BUFFER_FLAG_KEY_FRAME
                        } else {
                            0
                        }
                    muxer.writeSampleData(tracks.getValue(track), buf, info)
                    lastUs = maxOf(lastUs, info.presentationTimeUs)
                }
                if (!extractor.advance()) break
            }
            muxer.stop()
            started = false
            return mapOf(
                "path" to out.path,
                "actualStartMs" to actualStart / 1000,
                "durationMs" to lastUs / 1000,
            )
        } finally {
            extractor.release()
            try {
                if (started) muxer?.stop()
            } catch (_: Exception) {
            }
            try {
                muxer?.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun rotation(path: String): Int {
        val r = MediaMetadataRetriever()
        return try {
            r.setDataSource(path)
            r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                ?.toIntOrNull() ?: 0
        } catch (_: Exception) {
            0
        } finally {
            r.release()
        }
    }

    private companion object {
        const val CHANNEL = "kurandakimesaj/video_trim"
    }
}
