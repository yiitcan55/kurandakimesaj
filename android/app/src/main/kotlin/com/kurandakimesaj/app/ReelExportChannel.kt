package com.kurandakimesaj.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.Rect
import android.graphics.RectF
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.Crop
import androidx.media3.effect.GaussianBlur
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Presentation
import androidx.media3.effect.RgbMatrix
import androidx.media3.effect.ScaleAndRotateTransformation
import androidx.media3.effect.TextureOverlay
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import com.google.common.collect.ImmutableList
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Video Edit "Reelsi kaydet": cihazda gerçek MP4 üretir (K1 2026-11-21'de
 * kullanıcı kararıyla kaldırıldı). Media3 Transformer:
 *  - ANA girdi: arka plan videosu (efektleri GPU'da: RgbMatrix, GaussianBlur,
 *    Crop, döndür/aynala) ya da Flutter'ın çizdiği arka plan PNG'si (süreli).
 *  - ÜST katman: tek [BitmapOverlay]; her karede z-sırasıyla Canvas'a çizilir:
 *    Flutter'ın ürettiği şeffaf "bant" PNG'leri (yazı/ayet/görsel/kutu/altyazı)
 *    + video katmanlarının kareleri (MediaMetadataRetriever, renk matrisi
 *    Paint'le — Flutter `ColorFilter.matrix` ile AYNI 4x5 düzen).
 *  - Ses: ana videonun sesi (istenirse) + ayrı ses sekansları (müzik /
 *    tilavet / ayrılan ses), Media3 karıştırır.
 * Çıktı `cacheDir/reel_<ms>.mp4`; ilerleme Dart'a `progress` çağrısıyla gider.
 * iOS karşılığı: AppDelegate.swift `ReelExportChannel`.
 */
@OptIn(UnstableApi::class)
class ReelExportChannel(private val ctx: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL)
    private val main = Handler(Looper.getMainLooper())
    private var transformer: Transformer? = null
    private var overlay: LayersOverlay? = null

    /** Süren dışa aktarmanın yanıtı: iptalde Transformer dinleyiciyi
     *  çağırmaz, Dart beklemede kalmasın diye burada kapatılır. */
    private var pending: MethodChannel.Result? = null
    private var outFile: File? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "export" -> {
                if (transformer != null) {
                    return result.error("busy", "Bir dışa aktarma zaten sürüyor.", null)
                }
                val spec = call.arguments as? Map<*, *>
                    ?: return result.error("export_args", "Geçersiz istek", null)
                try {
                    start(spec, result)
                } catch (e: Exception) {
                    cleanup()
                    result.error("export_failed", e.message ?: "Video hazırlanamadı", null)
                }
            }
            "cancel" -> {
                transformer?.cancel()
                outFile?.delete() // iptalde dinleyici çağrılmaz; yarım dosya kalmasın
                pending?.error("cancelled", "İptal edildi", null)
                cleanup()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun cleanup() {
        transformer = null
        pending = null
        outFile = null
        overlay?.freeSources()
        overlay = null
    }

    private fun start(spec: Map<*, *>, result: MethodChannel.Result) {
        val w = (spec["w"] as Number).toInt()
        val h = (spec["h"] as Number).toInt()
        val durationMs = (spec["durationMs"] as Number).toLong()
        val bg = spec["bg"] as Map<*, *>
        val out = File(ctx.cacheDir, "reel_${System.currentTimeMillis()}.mp4")

        // ── Ana girdi ──────────────────────────────────────────────────────
        val bgUri = Uri.fromFile(File(bg["path"] as String))
        val bgIsVideo = bg["type"] == "video"
        val mainItem = if (bgIsVideo) {
            MediaItem.Builder()
                .setUri(bgUri)
                .setClippingConfiguration(
                    MediaItem.ClippingConfiguration.Builder()
                        .setEndPositionMs(durationMs)
                        .build(),
                )
                .build()
        } else {
            MediaItem.Builder().setUri(bgUri).setImageDurationMs(durationMs).build()
        }
        val effects = ArrayList<Effect>()
        if (bgIsVideo) effects.addAll(fxEffects(bg["fx"] as? Map<*, *>))
        effects.add(
            Presentation.createForWidthAndHeight(
                w, h, Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
            ),
        )
        val ov = LayersOverlay(w, h, spec["elements"] as? List<*> ?: emptyList<Any>())
        overlay = ov
        if (ov.hasContent) effects.add(OverlayEffect(ImmutableList.of<TextureOverlay>(ov)))

        val mainEdited = EditedMediaItem.Builder(mainItem)
            .setRemoveAudio(!bgIsVideo || bg["keepAudio"] != true)
            .setEffects(Effects(emptyList(), effects))
            .apply { if (!bgIsVideo) setFrameRate(30) }
            .build()

        // ── Ses sekansları ─────────────────────────────────────────────────
        val audioSeqs = (spec["audio"] as? List<*> ?: emptyList<Any>()).mapNotNull { seq ->
            val items = (seq as List<*>).map { a ->
                val m = a as Map<*, *>
                val clip = MediaItem.ClippingConfiguration.Builder()
                    .setStartPositionMs((m["startMs"] as Number).toLong())
                    .setEndPositionMs((m["endMs"] as Number).toLong())
                    .build()
                EditedMediaItem.Builder(
                    MediaItem.Builder()
                        .setUri(Uri.fromFile(File(m["path"] as String)))
                        .setClippingConfiguration(clip)
                        .build(),
                ).setRemoveVideo(true).build()
            }
            if (items.isEmpty()) null else EditedMediaItemSequence.Builder(items).build()
        }
        val mainSeq = EditedMediaItemSequence.Builder(listOf(mainEdited))
            // Ana girdide ses yoksa sessiz iz: diğer sesler karışabilsin.
            .experimentalSetForceAudioTrack(true)
            .build()
        val composition = Composition.Builder(listOf(mainSeq) + audioSeqs).build()

        val t = Transformer.Builder(ctx)
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    // İptal edildiyse yanıt zaten verildi (iki kez yanıt = çökme).
                    if (pending !== result) {
                        out.delete()
                        return
                    }
                    cleanup()
                    result.success(mapOf("path" to out.path))
                }

                override fun onError(
                    composition: Composition,
                    exportResult: ExportResult,
                    exportException: ExportException,
                ) {
                    out.delete()
                    if (pending !== result) return
                    cleanup()
                    result.error(
                        "export_failed",
                        "Video hazırlanamadı (${exportException.errorCodeName}).",
                        null,
                    )
                }
            })
            .build()
        transformer = t
        pending = result
        outFile = out
        t.start(composition, out.path)
        pollProgress(t)
    }

    private fun pollProgress(t: Transformer) {
        val holder = ProgressHolder()
        main.postDelayed(object : Runnable {
            override fun run() {
                if (transformer !== t) return
                if (t.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) {
                    channel.invokeMethod("progress", holder.progress)
                }
                main.postDelayed(this, 400)
            }
        }, 400)
    }

    /** Arka plan videosu efektleri — Flutter `FxView` sırası. */
    private fun fxEffects(fx: Map<*, *>?): List<Effect> {
        if (fx == null) return emptyList()
        val list = ArrayList<Effect>()
        (fx["matrix"] as? List<*>)?.let { m ->
            list.add(MatrixEffect(m.map { (it as Number).toFloat() }))
        }
        val blur = (fx["blur"] as? Number)?.toFloat() ?: 0f
        if (blur > 0) list.add(GaussianBlur(blur))
        (fx["crop"] as? List<*>)?.let { c ->
            val v = c.map { (it as Number).toFloat() }
            // NDC (−1..1): sol, sağ, alt, üst.
            list.add(Crop(-1 + 2 * v[0], 1 - 2 * v[2], -1 + 2 * v[3], 1 - 2 * v[1]))
        }
        val flip = fx["flipH"] == true
        val q = (fx["q"] as? Number)?.toInt() ?: 0
        if (flip || q != 0) {
            list.add(
                ScaleAndRotateTransformation.Builder()
                    .setScale(if (flip) -1f else 1f, 1f)
                    // Flutter RotatedBox saat yönünde; Media3 saat yönünün tersi.
                    .setRotationDegrees(-90f * q)
                    .build(),
            )
        }
        return list
    }

    /**
     * Flutter 4x5 renk matrisi (satır: r,g,b,a + 0–255 sapma) → Media3 4x4
     * (sütun düzeni). Opak videoda a=1: sapma 4. sütuna (alfa) /255 konur.
     */
    private class MatrixEffect(m: List<Float>) : RgbMatrix {
        private val mat = FloatArray(16).also { o ->
            for (r in 0 until 3) {
                for (c in 0 until 3) o[c * 4 + r] = m[r * 5 + c]
                o[3 * 4 + r] = m[r * 5 + 4] / 255f
            }
            o[15] = 1f
        }

        override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray = mat
    }

    /**
     * Tüm üst katmanlar tek bitmap'te. İçerik değişmediği karede aynı bitmap
     * döner (GPU'ya yeniden yüklenmez); değişince iki tampon arasında geçilir.
     */
    private class LayersOverlay(
        private val w: Int,
        private val h: Int,
        specs: List<*>,
    ) : BitmapOverlay() {
        private val elements: List<El> = specs.mapNotNull { e ->
            val m = e as Map<*, *>
            when (m["type"]) {
                "band" -> Band(m)
                // Bozuk/okunamayan video katmanı dışa aktarmayı düşürmez: atlanır.
                "video" -> try {
                    VideoEl(m)
                } catch (_: Exception) {
                    null
                }
                else -> null
            }
        }
        val hasContent get() = elements.isNotEmpty()
        private val buffers = arrayOf(
            Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888),
            Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888),
        )
        private var current = 0
        private var lastKey: String? = null

        override fun getBitmap(presentationTimeUs: Long): Bitmap {
            val ms = presentationTimeUs / 1000
            val key = elements.joinToString("|") { it.keyAt(ms) }
            if (key == lastKey) return buffers[current]
            lastKey = key
            current = 1 - current
            val bmp = buffers[current]
            val canvas = Canvas(bmp)
            canvas.drawColor(0, PorterDuff.Mode.CLEAR)
            for (el in elements) el.draw(canvas, ms)
            return bmp
        }

        fun freeSources() {
            elements.forEach { it.release() }
        }

        private interface El {
            fun keyAt(ms: Long): String
            fun draw(canvas: Canvas, ms: Long)
            fun release() {}
        }

        /** Şeffaf PNG parçaları: [startMs, endMs) aralığında biri görünür. */
        private inner class Band(m: Map<*, *>) : El {
            private val segs = (m["segments"] as List<*>).map {
                val s = it as Map<*, *>
                Triple(
                    (s["startMs"] as Number).toLong(),
                    (s["endMs"] as Number).toLong(),
                    s["path"] as String,
                )
            }
            private var loadedPath: String? = null
            private var loaded: Bitmap? = null

            private fun segAt(ms: Long) = segs.firstOrNull { ms >= it.first && ms < it.second }

            override fun keyAt(ms: Long) = segAt(ms)?.third ?: "-"

            override fun draw(canvas: Canvas, ms: Long) {
                val path = segAt(ms)?.third ?: return
                if (path != loadedPath) {
                    loaded = BitmapFactory.decodeFile(path)
                    loadedPath = path
                }
                val b = loaded ?: return
                canvas.drawBitmap(b, null, Rect(0, 0, w, h), PAINT)
            }
        }

        /** Video katmanı: kaynağın karesi + efekt, konum/ölçek/dönüş/saydamlık. */
        private inner class VideoEl(m: Map<*, *>) : El {
            private val startMs = (m["startMs"] as Number).toLong()
            private val endMs = (m["endMs"] as Number).toLong()
            private val cx = (m["cx"] as Number).toFloat()
            private val cy = (m["cy"] as Number).toFloat()
            private val dw = (m["w"] as Number).toFloat()
            private val dh = (m["h"] as Number).toFloat()
            private val rot = (m["rotation"] as Number).toFloat()
            private val fx = m["fx"] as? Map<*, *>
            private val crop = (fx?.get("crop") as? List<*>)?.map { (it as Number).toFloat() }
                ?: listOf(0f, 0f, 0f, 0f)
            private val q = (fx?.get("q") as? Number)?.toInt() ?: 0
            private val flip = fx?.get("flipH") == true
            private val blur = (fx?.get("blur") as? Number)?.toFloat() ?: 0f
            private val retriever = MediaMetadataRetriever().apply {
                setDataSource(m["path"] as String)
            }
            private val srcDurMs = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0L
            private val paint = Paint(Paint.FILTER_BITMAP_FLAG).apply {
                alpha = ((m["opacity"] as Number).toFloat() * 255).roundToInt().coerceIn(0, 255)
                (fx?.get("matrix") as? List<*>)?.let { mm ->
                    colorFilter = ColorMatrixColorFilter(
                        ColorMatrix(mm.map { (it as Number).toFloat() }.toFloatArray()),
                    )
                }
            }
            private var frameStep = -1L
            private var frame: Bitmap? = null

            private fun localMs(ms: Long): Long? {
                if (ms < startMs || ms >= endMs) return null
                val l = ms - startMs
                return if (l >= srcDurMs) null else l
            }

            // ponytail: katman videosu ~15 fps'de örneklenir (küçük alan, hız);
            // akıcılık gerekirse MediaCodec ile sıralı çözmeye geç.
            override fun keyAt(ms: Long) = localMs(ms)?.let { "v${it / STEP_MS}" } ?: "-"

            override fun draw(canvas: Canvas, ms: Long) {
                val l = localMs(ms) ?: return
                val step = l / STEP_MS
                if (step != frameStep) {
                    frame = grab(step * STEP_MS)
                    frameStep = step
                }
                val src = frame ?: return
                val srcRect = Rect(
                    (src.width * crop[0]).roundToInt(),
                    (src.height * crop[1]).roundToInt(),
                    (src.width * (1 - crop[2])).roundToInt(),
                    (src.height * (1 - crop[3])).roundToInt(),
                )
                // Döndürmeden önceki kutu (Flutter FxView `pre`).
                val pw = if (q % 2 == 1) dh else dw
                val ph = if (q % 2 == 1) dw else dh
                canvas.save()
                canvas.translate(cx, cy)
                canvas.rotate(Math.toDegrees(rot.toDouble()).toFloat() + 90f * q)
                if (flip) canvas.scale(-1f, 1f)
                val dst = RectF(-pw / 2, -ph / 2, pw / 2, ph / 2)
                if (blur > 0) {
                    // ponytail: gerçek Gauss yerine küçült-büyüt (Canvas'ta
                    // RenderEffect yok); önizlemeden biraz farklı olabilir.
                    val f = max(2f, blur)
                    val sw = max(1, (srcRect.width() / f).roundToInt())
                    val sh = max(1, (srcRect.height() / f).roundToInt())
                    val small = Bitmap.createBitmap(sw, sh, Bitmap.Config.ARGB_8888)
                    Canvas(small).drawBitmap(src, srcRect, Rect(0, 0, sw, sh), PAINT)
                    canvas.drawBitmap(small, null, dst, paint)
                    small.recycle()
                } else {
                    canvas.drawBitmap(src, srcRect, dst, paint)
                }
                canvas.restore()
            }

            private fun grab(ms: Long): Bitmap? = try {
                val side = max(dw, dh).roundToInt().coerceAtLeast(16)
                if (Build.VERSION.SDK_INT >= 27) {
                    retriever.getScaledFrameAtTime(
                        ms * 1000, MediaMetadataRetriever.OPTION_CLOSEST, side, side,
                    )
                } else {
                    retriever.getFrameAtTime(ms * 1000, MediaMetadataRetriever.OPTION_CLOSEST)
                }
            } catch (_: Exception) {
                null
            }

            override fun release() {
                try {
                    retriever.release()
                } catch (_: Exception) {
                }
            }
        }

        private companion object {
            const val STEP_MS = 66L
            val PAINT = Paint(Paint.FILTER_BITMAP_FLAG)
        }
    }

    private companion object {
        const val CHANNEL = "kurandakimesaj/reel_export"
    }
}
