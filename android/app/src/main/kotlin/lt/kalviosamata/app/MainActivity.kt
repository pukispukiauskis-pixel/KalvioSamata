package lt.kalviosamata.app

import android.content.ContentValues
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    companion object {
        private const val MEDIA_CHANNEL = "lt.kalviosamata.app/media"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveJpegToGallery" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName") ?: "KalvioSamata_dizainas.jpg"
                        if (bytes == null || bytes.isEmpty()) {
                            result.error("INVALID_ARGS", "Paveikslėlio duomenys tušti.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(saveJpeg(bytes, fileName))
                        } catch (e: Exception) {
                            result.error("SAVE_ERROR", e.message ?: "Nepavyko išsaugoti JPEG.", null)
                        }
                    }

                    "savePdfToDownloads" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName") ?: "Pasiulymas.pdf"
                        if (bytes == null || bytes.isEmpty()) {
                            result.error("INVALID_ARGS", "PDF duomenys tušti.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(savePdf(bytes, fileName))
                        } catch (e: Exception) {
                            result.error("SAVE_ERROR", e.message ?: "Nepavyko išsaugoti PDF.", null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun saveJpeg(bytes: ByteArray, rawFileName: String): String {
        val safeName = if (rawFileName.lowercase().endsWith(".jpg") ||
            rawFileName.lowercase().endsWith(".jpeg")
        ) {
            rawFileName
        } else {
            "$rawFileName.jpg"
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = applicationContext.contentResolver
            val relativePath = "${Environment.DIRECTORY_PICTURES}/KalvioSamata"
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, safeName)
                put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                put(MediaStore.Images.Media.RELATIVE_PATH, relativePath)
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }

            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Nepavyko sukurti failo galerijoje.")

            try {
                resolver.openOutputStream(uri)?.use { stream ->
                    stream.write(bytes)
                    stream.flush()
                } ?: throw IllegalStateException("Nepavyko atidaryti srauto į galeriją.")

                values.clear()
                values.put(MediaStore.Images.Media.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                return "$relativePath/$safeName"
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        } else {
            @Suppress("DEPRECATION")
            val picturesDir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
                "KalvioSamata"
            )
            if (!picturesDir.exists()) {
                picturesDir.mkdirs()
            }
            val outFile = File(picturesDir, safeName)
            FileOutputStream(outFile).use { stream ->
                stream.write(bytes)
                stream.flush()
            }
            MediaScannerConnection.scanFile(
                applicationContext,
                arrayOf(outFile.absolutePath),
                arrayOf("image/jpeg"),
                null
            )
            return outFile.absolutePath
        }
    }

    private fun savePdf(bytes: ByteArray, rawFileName: String): String {
        val safeName = if (rawFileName.lowercase().endsWith(".pdf")) {
            rawFileName
        } else {
            "$rawFileName.pdf"
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = applicationContext.contentResolver
            val relativePath = "${Environment.DIRECTORY_DOWNLOADS}/KalvioSamata"
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                put(MediaStore.Downloads.MIME_TYPE, "application/pdf")
                put(MediaStore.Downloads.RELATIVE_PATH, relativePath)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }

            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Nepavyko sukurti PDF failo atsisiuntimuose.")

            try {
                resolver.openOutputStream(uri)?.use { stream ->
                    stream.write(bytes)
                    stream.flush()
                } ?: throw IllegalStateException("Nepavyko įrašyti PDF failo.")

                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                return "$relativePath/$safeName"
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        } else {
            @Suppress("DEPRECATION")
            val downloadsDir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                "KalvioSamata"
            )
            if (!downloadsDir.exists()) {
                downloadsDir.mkdirs()
            }
            val outFile = File(downloadsDir, safeName)
            FileOutputStream(outFile).use { stream ->
                stream.write(bytes)
                stream.flush()
            }
            return outFile.absolutePath
        }
    }
}
