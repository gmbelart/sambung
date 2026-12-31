package dev.sambung.sambung

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.util.ArrayDeque
import java.util.concurrent.Executors

/**
 * Menyimpan berkas hasil unduhan SFTP di Android lewat pemilih dokumen sistem
 * (`ACTION_CREATE_DOCUMENT`). Isi berkas sementara disalin di thread latar agar
 * antarmuka tetap lancar, lalu berkas sementaranya dihapus baik saat berhasil,
 * gagal, maupun dibatalkan.
 */
class FileSaver(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private data class PendingSave(
        val sourcePath: String,
        val fileName: String,
        val result: MethodChannel.Result,
    )

    private val picker = FilePicker(activity)
    private val queue = ArrayDeque<PendingSave>()
    private var current: PendingSave? = null
    private val io = Executors.newSingleThreadExecutor()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "pickFiles") {
            picker.pick(result)
            return
        }
        if (call.method != "saveFile") {
            result.notImplemented()
            return
        }
        val sourcePath = call.argument<String>("sourcePath")
        val fileName = call.argument<String>("fileName")
        if (sourcePath.isNullOrEmpty() || fileName.isNullOrEmpty()) {
            result.error("argumen", "sourcePath dan fileName wajib diisi", null)
            return
        }
        queue.addLast(PendingSave(sourcePath, fileName, result))
        if (current == null) launchNext()
    }

    @Suppress("DEPRECATION")
    private fun launchNext() {
        val next = queue.pollFirst() ?: return
        current = next
        try {
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_TITLE, next.fileName)
            }
            activity.startActivityForResult(intent, REQUEST_CREATE_DOCUMENT)
        } catch (e: Exception) {
            current = null
            deleteQuietly(next.sourcePath)
            next.result.error("gagal", e.toString(), null)
            launchNext()
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CREATE_DOCUMENT) {
            return picker.onActivityResult(requestCode, resultCode, data)
        }
        val pending = current ?: return true
        current = null

        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            deleteQuietly(pending.sourcePath)
            pending.result.success(false)
            launchNext()
            return true
        }

        copyInBackground(pending, uri)
        launchNext()
        return true
    }

    private fun copyInBackground(pending: PendingSave, uri: Uri) {
        io.execute {
            val source = File(pending.sourcePath)
            try {
                val out = activity.contentResolver.openOutputStream(uri)
                    ?: throw IllegalStateException("Tidak bisa membuka tujuan simpan")
                out.use { output ->
                    FileInputStream(source).use { input ->
                        input.copyTo(output, BUFFER_SIZE)
                    }
                    output.flush()
                }
                activity.runOnUiThread { pending.result.success(true) }
            } catch (e: Exception) {
                activity.runOnUiThread {
                    pending.result.error("gagal", e.message ?: e.toString(), null)
                }
            } finally {
                deleteQuietly(pending.sourcePath)
            }
        }
    }

    private fun deleteQuietly(path: String) {
        try {
            val file = File(path)
            if (file.exists()) file.delete()
        } catch (_: Exception) {
        }
    }

    private companion object {
        const val REQUEST_CREATE_DOCUMENT = 5051
        const val BUFFER_SIZE = 64 * 1024
    }
}
