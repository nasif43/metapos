package com.metaposbd.metapos

import android.content.ContentValues
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val DOWNLOADS_CHANNEL = "com.metaposbd.metapos/downloads"
    }

    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DOWNLOADS_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "savePdfToDownloads") {
                    val rawFileName = call.argument<String>("fileName")
                    val bytes = call.argument<ByteArray>("bytes")
                    val mimeType = call.argument<String>("mimeType") ?: "application/pdf"

                    if (rawFileName.isNullOrBlank() || bytes == null) {
                        result.error(
                            "INVALID_ARGS",
                            "fileName and bytes are required",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    val safeFileName = File(rawFileName).name.ifBlank { "document.pdf" }
                    ioExecutor.execute {
                        saveToDownloads(safeFileName, bytes, mimeType, result)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun saveToDownloads(
        fileName: String,
        bytes: ByteArray,
        mimeType: String,
        result: MethodChannel.Result
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            var insertedUri: Uri? = null
            try {
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                    put(MediaStore.Downloads.MIME_TYPE, mimeType)
                    put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }

                val uri = contentResolver.insert(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    values
                ) ?: throw IOException("Failed to create MediaStore Downloads entry")
                insertedUri = uri

                val outStream = contentResolver.openOutputStream(uri)
                    ?: throw IOException("Failed to open MediaStore output stream")
                outStream.use { stream ->
                    stream.write(bytes)
                    stream.flush()
                }

                val publishValues = ContentValues().apply {
                    put(MediaStore.Downloads.IS_PENDING, 0)
                }
                contentResolver.update(uri, publishValues, null, null)

                var resolvedName = fileName
                contentResolver.query(
                    uri,
                    arrayOf(MediaStore.Downloads.DISPLAY_NAME),
                    null,
                    null,
                    null
                )?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(MediaStore.Downloads.DISPLAY_NAME)
                        if (idx >= 0) {
                            cursor.getString(idx)?.let { name ->
                                if (name.isNotBlank()) {
                                    resolvedName = name
                                }
                            }
                        }
                    }
                }

                mainHandler.post {
                    result.success("Download/$resolvedName")
                }
            } catch (e: Exception) {
                insertedUri?.let { uri ->
                    try {
                        contentResolver.delete(uri, null, null)
                    } catch (_: Exception) {
                    }
                }
                mainHandler.post {
                    result.error(
                        "SAVE_FAILED",
                        e.message ?: "Failed to save PDF via MediaStore",
                        null
                    )
                }
            }
        } else {
            try {
                @Suppress("DEPRECATION")
                val downloadsDir = Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_DOWNLOADS
                )
                if (!downloadsDir.exists() && !downloadsDir.mkdirs()) {
                    throw IOException("Could not create public Downloads directory")
                }

                val target = resolveUniqueLegacyFile(downloadsDir, fileName)
                FileOutputStream(target).use { fos ->
                    fos.write(bytes)
                    fos.flush()
                }

                MediaScannerConnection.scanFile(
                    applicationContext,
                    arrayOf(target.absolutePath),
                    arrayOf(mimeType),
                    null
                )

                mainHandler.post {
                    result.success(target.absolutePath)
                }
            } catch (e: SecurityException) {
                mainHandler.post {
                    result.error(
                        "PERMISSION_DENIED",
                        e.message ?: "Storage permission denied on legacy Android",
                        null
                    )
                }
            } catch (e: IOException) {
                mainHandler.post {
                    result.error(
                        "SAVE_FAILED",
                        e.message ?: "Failed to write PDF to Downloads",
                        null
                    )
                }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error(
                        "SAVE_FAILED",
                        e.message ?: "Unexpected error saving PDF",
                        null
                    )
                }
            }
        }
    }

    private fun resolveUniqueLegacyFile(dir: File, fileName: String): File {
        var candidate = File(dir, fileName)
        if (!candidate.exists()) {
            return candidate
        }
        val dotIndex = fileName.lastIndexOf('.')
        val base = if (dotIndex > 0) fileName.substring(0, dotIndex) else fileName
        val ext = if (dotIndex > 0) fileName.substring(dotIndex) else ""
        var index = 1
        while (candidate.exists()) {
            candidate = File(dir, "$base ($index)$ext")
            index++
        }
        return candidate
    }

    override fun getInitialRoute(): String? {
        val customRoute = intent.getStringExtra("route")
        if (customRoute != null && customRoute.isNotEmpty()) {
            return customRoute
        }
        return super.getInitialRoute()
    }

    override fun onDestroy() {
        ioExecutor.shutdown()
        super.onDestroy()
    }
}
