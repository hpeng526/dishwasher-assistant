package io.github.hpeng526.dishwasher_assistant

import android.graphics.Bitmap
import android.graphics.Matrix
import android.media.MediaMetadataRetriever
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import kotlin.math.*

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "panel/frames")
            .setMethodCallHandler { call, result ->
                if (call.method != "sample") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.arguments as String
                Thread {
                    try {
                        val data = extract(path)
                        runOnUiThread { result.success(data) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("decode", "无法读取此视频", null) }
                    }
                }.start()
            }
    }

    private fun extract(path: String): Map<String, Any> {
        val video = MediaMetadataRetriever()
        try {
            video.setDataSource(path)
            fun meta(key: Int) = video.extractMetadata(key)?.toIntOrNull() ?: 0
            val ms = min(10000, meta(MediaMetadataRetriever.METADATA_KEY_DURATION))
            require(ms >= 1000)
            val angle = meta(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
            val w = meta(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
            val h = meta(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
            val portrait = if (angle % 180 != 0) w > h else h > w
            val count = ceil(ms / 1000.0 * if (ms <= 4000) 10 else 6).toInt()
            val frames = ArrayList<ByteArray>()
            for (i in 0 until count) {
                val time = ((i + 0.3) * ms * 1000 / count).toLong()
                val raw = video.getScaledFrameAtTime(time, MediaMetadataRetriever.OPTION_CLOSEST,
                    1080, 1080) ?: error("frame")
                // Most Android decoders already apply the movie's display transform.
                val bitmap = if (angle % 180 != 0 && (raw.height > raw.width) != portrait) {
                    Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height,
                        Matrix().apply { postRotate(angle.toFloat()) }, true)
                } else raw
                val stream = ByteArrayOutputStream()
                check(bitmap.compress(Bitmap.CompressFormat.JPEG, 92, stream))
                frames.add(stream.toByteArray())
                if (bitmap !== raw) bitmap.recycle()
                raw.recycle()
            }
            return mapOf("ms" to ms, "frames" to frames)
        } finally {
            video.release()
        }
    }
}
