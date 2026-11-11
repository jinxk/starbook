package com.jinxk.starbook

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    // One byte over the limit lets Dart tell a file at the limit from a larger one.
    private val limit = 50 * 1024 * 1024 + 1
    private val pickFolder = 4207
    private val access =
        Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    private var picking: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "starbook/folder")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pick" -> pick(result)
                    "forget" -> {
                        runCatching {
                            contentResolver.releasePersistableUriPermission(
                                Uri.parse(call.argument<String>("uri")),
                                access,
                            )
                        }
                        result.success(null)
                    }
                    "list", "read", "write", "delete" -> Thread {
                        val done = runCatching { folder(call) }
                        runOnUiThread {
                            done.fold(
                                { result.success(it) },
                                { result.error("folder", it.message, null) },
                            )
                        }
                    }.start()
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "starbook/open")
            .setMethodCallHandler { call, result ->
                if (call.method == "ttsSettings") {
                    result.success(
                        runCatching {
                            startActivity(Intent("com.android.settings.TTS_SETTINGS"))
                        }.isSuccess,
                    )
                    return@setMethodCallHandler
                }
                if (call.method != "take") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val uri = fileUri(intent)
                intent = Intent()
                if (uri == null) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                Thread {
                    val bytes = read(uri)
                    val name = nameOf(uri)
                    runOnUiThread {
                        result.success(mapOf("name" to name, "bytes" to bytes))
                    }
                }.start()
            }
    }

    private fun pick(result: MethodChannel.Result) {
        if (picking != null) {
            result.success(null)
            return
        }
        picking = result
        try {
            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), pickFolder)
        } catch (e: Exception) {
            picking = null
            result.error("folder", e.message, null)
        }
    }

    @Deprecated("FlutterActivity has no other way to get a result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != pickFolder) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = picking ?: return
        picking = null
        val tree = data?.data
        if (resultCode != Activity.RESULT_OK || tree == null) {
            result.success(null)
            return
        }
        try {
            contentResolver.takePersistableUriPermission(tree, access)
            val name = contentResolver
                .query(top(tree), arrayOf(Document.COLUMN_DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
            result.success(mapOf("uri" to tree.toString(), "name" to (name ?: "Folder")))
        } catch (e: Exception) {
            result.error("folder", e.message, null)
        }
    }

    private fun top(tree: Uri): Uri =
        DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))

    private class Child(val uri: Uri, val name: String, val modified: Long)

    private fun children(tree: Uri): List<Child> {
        val list = DocumentsContract.buildChildDocumentsUriUsingTree(
            tree,
            DocumentsContract.getTreeDocumentId(tree),
        )
        val columns = arrayOf(
            Document.COLUMN_DOCUMENT_ID,
            Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_LAST_MODIFIED,
            Document.COLUMN_MIME_TYPE,
        )
        val cursor = contentResolver.query(list, columns, null, null, null)
            ?: error("folder cannot be read")
        return cursor.use { c ->
            buildList {
                while (c.moveToNext()) {
                    if (c.getString(3) == Document.MIME_TYPE_DIR) continue
                    val name = c.getString(1) ?: continue
                    add(
                        Child(
                            DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0)),
                            name,
                            c.getLong(2),
                        ),
                    )
                }
            }
        }
    }

    private fun folder(call: MethodCall): Any? {
        val tree = Uri.parse(call.argument<String>("uri"))
        val files = children(tree)
        if (call.method == "list") {
            return files.map { mapOf("name" to it.name, "modified" to it.modified) }
        }
        val name = call.argument<String>("name")
        val found = files.firstOrNull { it.name == name }?.uri
        return when (call.method) {
            "read" -> contentResolver.openInputStream(found ?: error("no such file"))!!
                .use { it.readBytes() }
            "write" -> {
                val file = found ?: DocumentsContract.createDocument(
                    contentResolver,
                    top(tree),
                    "application/octet-stream",
                    name!!,
                ) ?: error("file cannot be made")
                contentResolver.openOutputStream(file, "wt")!!
                    .use { it.write(call.argument<ByteArray>("bytes")!!) }
                null
            }
            else -> {
                if (found != null) DocumentsContract.deleteDocument(contentResolver, found)
                null
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    private fun fileUri(intent: Intent): Uri? = when (intent.action) {
        Intent.ACTION_VIEW -> intent.data
        Intent.ACTION_SEND ->
            if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
        else -> null
    }

    private fun nameOf(uri: Uri): String {
        val shown = runCatching {
            contentResolver
                .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
        }.getOrNull()
        return shown?.takeIf { it.isNotBlank() } ?: "Shared file"
    }

    private fun read(uri: Uri): ByteArray = try {
        val out = ByteArrayOutputStream()
        contentResolver.openInputStream(uri)?.use { input ->
            val buffer = ByteArray(64 * 1024)
            while (out.size() < limit) {
                val n = input.read(buffer, 0, minOf(buffer.size, limit - out.size()))
                if (n < 0) break
                out.write(buffer, 0, n)
            }
        }
        out.toByteArray()
    } catch (e: Exception) {
        ByteArray(0)
    }
}
