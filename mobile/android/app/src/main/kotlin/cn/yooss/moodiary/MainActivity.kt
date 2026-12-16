package cn.yooss.moodiary

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.IOException

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val CHANNEL = "cn.yooss.moodiary/pdf_export"
        private const val UPDATE_CHANNEL = "cn.yooss.moodiary/app_update"
        private const val PDF_MIME = "application/pdf"
        private const val DEFAULT_FOLDER_NAME = "Moodiary"
        private const val MAX_RENDER_WIDTH = 2400
    }

    private var pendingPick: MethodChannel.Result? = null

    private var pdfPath: String? = null
    private var pdfPfd: ParcelFileDescriptor? = null
    private var pdfRenderer: PdfRenderer? = null

    private val folderPicker =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { activityResult ->
            val pending = pendingPick
            pendingPick = null
            if (pending == null) return@registerForActivityResult
            if (activityResult.resultCode != Activity.RESULT_OK) {
                pending.success(null)
                return@registerForActivityResult
            }
            val uri = activityResult.data?.data
            if (uri == null) {
                pending.success(null)
                return@registerForActivityResult
            }
            try {
                val flags =
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                contentResolver.takePersistableUriPermission(uri, flags)
            } catch (_: SecurityException) {
                // 个别文件提供方不给持久授权，本次仍可读写
            }
            pending.success(mapOf("uri" to uri.toString(), "label" to treeLabel(uri)))
        }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "pickFolder" -> pickFolder(result)
                        "savePdf" -> savePdf(call, result)
                        "pdfPageCount" -> {
                            val path = call.argument<String>("path") ?: ""
                            result.success(pdfPageCount(path))
                        }
                        "renderPdfPage" -> renderPdfPage(call, result)
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("PDF_EXPORT", e.message ?: e.javaClass.simpleName, null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATE_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "getCacheDir" -> result.success(cacheDir.absolutePath)
                        "canInstall" -> result.success(
                            Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                                packageManager.canRequestPackageInstalls()
                        )
                        "installApk" -> installApk(call, result)
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error(
                        "APP_UPDATE",
                        e.message ?: e.javaClass.simpleName,
                        null
                    )
                }
            }
    }

    private fun installApk(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        if (path.isNullOrBlank()) {
            result.error("APP_UPDATE", "missing apk path", null)
            return
        }
        val file = File(path)
        if (!file.exists()) {
            result.error("APP_UPDATE", "安装包不存在", null)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            try {
                val settings = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
                startActivity(settings)
            } catch (_: Exception) {
                try {
                    startActivity(
                        Intent(Settings.ACTION_SECURITY_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                    )
                } catch (_: Exception) {
                    // 设置页不可用时仍返回 need_permission，由前端提示用户手动开启
                }
            }
            result.success("need_permission")
            return
        }
        val uri = FileProvider.getUriForFile(
            this,
            "$packageName.fileprovider",
            file
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_ACTIVITY_NEW_TASK
            )
        }
        startActivity(intent)
        result.success("started")
    }

    override fun onDestroy() {
        closeRenderer()
        pendingPick?.success(null)
        pendingPick = null
        super.onDestroy()
    }

    private fun pickFolder(result: MethodChannel.Result) {
        pendingPick?.success(null)
        pendingPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
            )
        }
        try {
            folderPicker.launch(intent)
        } catch (e: Exception) {
            pendingPick = null
            result.error("PICK_FOLDER", e.message ?: "cannot open folder picker", null)
        }
    }

    private fun treeLabel(uri: Uri): String {
        val docId = try {
            DocumentsContract.getTreeDocumentId(uri)
        } catch (_: Exception) {
            return uri.toString()
        }
        val idx = docId.indexOf(':')
        if (idx < 0) return docId
        val volume = docId.substring(0, idx)
        val rel = docId.substring(idx + 1)
        return when {
            volume == "primary" -> rel.ifEmpty { "/" }
            rel.isEmpty() -> volume
            else -> "$volume/$rel"
        }
    }

    private fun savePdf(call: MethodCall, result: MethodChannel.Result) {
        val sourcePath = call.argument<String>("sourcePath")
            ?: throw IOException("missing sourcePath")
        val source = File(sourcePath)
        if (!source.exists()) throw IOException("PDF 文件不存在")
        val fileName = call.argument<String>("fileName")
            ?.takeIf { it.isNotBlank() }
            ?: source.name
        val folderUri = call.argument<String>("folderUri").orEmpty()
        val savedPath = if (folderUri.isNotEmpty()) {
            saveToTree(Uri.parse(folderUri), source, fileName)
        } else {
            saveToDefault(source, fileName)
        }
        result.success(mapOf("path" to savedPath))
    }

    private fun saveToTree(treeUri: Uri, source: File, fileName: String): String {
        val docId = try {
            DocumentsContract.getTreeDocumentId(treeUri)
        } catch (e: Exception) {
            throw IOException("无效的保存文件夹")
        }
        val parentUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
        val created = DocumentsContract.createDocument(
            contentResolver, parentUri, PDF_MIME, fileName
        ) ?: throw IOException("无法在该文件夹中创建文件")
        try {
            val out = contentResolver.openOutputStream(created, "w")
                ?: throw IOException("无法写入文件")
            out.use { output ->
                FileInputStream(source).use { input -> input.copyTo(output) }
            }
        } catch (e: Exception) {
            try {
                DocumentsContract.deleteDocument(contentResolver, created)
            } catch (_: Exception) {
            }
            throw e
        }
        val label = treeLabel(treeUri)
        val actualName = try {
            DocumentsContract.getDocumentId(created).substringAfterLast('/')
        } catch (_: Exception) {
            fileName
        }
        return if (label.isEmpty()) actualName else "$label/$actualName"
    }

    private fun saveToDefault(source: File, fileName: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, PDF_MIME)
                put(
                    MediaStore.Downloads.RELATIVE_PATH,
                    Environment.DIRECTORY_DOWNLOADS + "/" + DEFAULT_FOLDER_NAME,
                )
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI, values
            ) ?: throw IOException("无法在下载目录中创建文件")
            try {
                val out = contentResolver.openOutputStream(uri)
                    ?: throw IOException("无法写入文件")
                out.use { output ->
                    FileInputStream(source).use { input -> input.copyTo(output) }
                }
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
            } catch (e: Exception) {
                try {
                    contentResolver.delete(uri, null, null)
                } catch (_: Exception) {
                }
                throw e
            }
            val actualName = try {
                contentResolver.query(
                    uri, arrayOf(MediaStore.Downloads.DISPLAY_NAME), null, null, null
                )?.use { cursor ->
                    if (cursor.moveToFirst()) cursor.getString(0) else null
                }
            } catch (_: Exception) {
                null
            } ?: fileName
            return "${Environment.DIRECTORY_DOWNLOADS}/$DEFAULT_FOLDER_NAME/$actualName"
        }
        val granted = checkSelfPermission(
            android.Manifest.permission.WRITE_EXTERNAL_STORAGE
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                DEFAULT_FOLDER_NAME,
            )
            if (dir.exists() || dir.mkdirs()) {
                try {
                    val target = uniqueFile(dir, fileName)
                    target.outputStream().use { output ->
                        FileInputStream(source).use { input -> input.copyTo(output) }
                    }
                    return "${Environment.DIRECTORY_DOWNLOADS}/$DEFAULT_FOLDER_NAME/${target.name}"
                } catch (_: IOException) {
                }
            }
        }
        val fallback = File(getExternalFilesDir(null), "exports")
        if (!fallback.exists() && !fallback.mkdirs()) throw IOException("无法创建导出目录")
        val target = uniqueFile(fallback, fileName)
        target.outputStream().use { output ->
            FileInputStream(source).use { input -> input.copyTo(output) }
        }
        return target.absolutePath
    }

    private fun uniqueFile(dir: File, fileName: String): File {
        val dot = fileName.lastIndexOf('.')
        val base = if (dot > 0) fileName.substring(0, dot) else fileName
        val ext = if (dot > 0) fileName.substring(dot) else ""
        var candidate = File(dir, fileName)
        var n = 1
        while (candidate.exists()) {
            candidate = File(dir, "$base ($n)$ext")
            n++
        }
        return candidate
    }

    private fun pdfPageCount(path: String): Int {
        val renderer = openRenderer(path)
        return renderer.pageCount
    }

    private fun renderPdfPage(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path") ?: throw IOException("missing path")
        val index = call.argument<Int>("index") ?: 0
        val requestedWidth = call.argument<Int>("width") ?: 1080
        val renderer = openRenderer(path)
        if (index < 0 || index >= renderer.pageCount) {
            throw IOException("页码超出范围")
        }
        val page = renderer.openPage(index)
        try {
            val width = requestedWidth.coerceIn(360, MAX_RENDER_WIDTH)
            val scale = width.toFloat() / page.width.toFloat()
            val height = (page.height * scale).toInt().coerceAtLeast(1)
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            try {
                bitmap.eraseColor(Color.WHITE)
                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                val out = ByteArrayOutputStream()
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
                result.success(out.toByteArray())
            } finally {
                bitmap.recycle()
            }
        } finally {
            page.close()
        }
    }

    private fun openRenderer(path: String): PdfRenderer {
        if (path == pdfPath && pdfRenderer != null) return pdfRenderer!!
        closeRenderer()
        val file = File(path)
        if (!file.exists()) throw IOException("PDF 文件不存在")
        val pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        try {
            val renderer = PdfRenderer(pfd)
            pdfPath = path
            pdfPfd = pfd
            pdfRenderer = renderer
            return renderer
        } catch (e: Exception) {
            try {
                pfd.close()
            } catch (_: Exception) {
            }
            throw e
        }
    }

    private fun closeRenderer() {
        try {
            pdfRenderer?.close()
        } catch (_: Exception) {
        }
        try {
            pdfPfd?.close()
        } catch (_: Exception) {
        }
        pdfRenderer = null
        pdfPfd = null
        pdfPath = null
    }
}
