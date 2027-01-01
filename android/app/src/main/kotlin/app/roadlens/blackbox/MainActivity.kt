package app.roadlens.blackbox

import android.content.Intent
import android.graphics.Bitmap
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.MediaCodecList
import android.media.MediaMetadataRetriever
import android.media.MediaRecorder
import android.net.Uri
import android.provider.Settings
import android.util.Size
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "blackbox/device")
            .setMethodCallHandler { call, result ->
                if (call.method == "settings") {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null)))
                    result.success(null)
                    return@setMethodCallHandler
                }
                worker.execute {
                    try {
                        val value: Any = when (call.method) {
                            "freeBytes" -> filesDir.usableSpace
                            "profiles" -> profiles(call.arguments as String)
                            "thumbnail" -> thumbnail(call.arguments as String)
                            else -> return@execute runOnUiThread { result.notImplemented() }
                        }
                        runOnUiThread { result.success(value) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error(call.method, e.javaClass.simpleName, null) }
                    }
                }
            }
    }

    private fun profiles(id: String): List<String> {
        val info = getSystemService(CameraManager::class.java).getCameraCharacteristics(id)
        val streams = info.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            ?: return emptyList()
        val ranges = info.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
            ?: return emptyList()
        val sizes = streams.getOutputSizes(MediaRecorder::class.java) ?: return emptyList()
        val encoders = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.filter {
            it.isEncoder && "video/avc" in it.supportedTypes
        }.mapNotNull { it.getCapabilitiesForType("video/avc").videoCapabilities }
        fun supports(width: Int, height: Int, fps: Int): Boolean {
            val size = Size(width, height)
            if (size !in sizes || ranges.none { it.contains(fps) }) return false
            val frameNs = streams.getOutputMinFrameDuration(MediaRecorder::class.java, size)
            if (frameNs > 0 && frameNs * fps > 1_010_000_000L) return false
            return encoders.any { it.areSizeAndRateSupported(width, height, fps.toDouble()) }
        }
        return buildList {
            if (supports(1280, 720, 30)) add("hd30")
            if (supports(1920, 1080, 30)) add("fhd30")
            if (supports(1920, 1080, 60)) add("fhd60")
        }
    }

    private fun thumbnail(path: String): Map<String, Any> {
        val reader = MediaMetadataRetriever()
        try {
            reader.setDataSource(path)
            val duration = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
            val picture = if (android.os.Build.VERSION.SDK_INT >= 27) {
                reader.getScaledFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 480, 320)
            } else {
                reader.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            } ?: error("No video frame")
            val output = ByteArrayOutputStream()
            picture.compress(Bitmap.CompressFormat.JPEG, 82, output)
            picture.recycle()
            return mapOf("bytes" to output.toByteArray(), "ms" to (duration?.toLongOrNull() ?: 0L))
        } finally {
            reader.release()
        }
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }
}
