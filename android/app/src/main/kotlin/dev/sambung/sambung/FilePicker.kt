package dev.sambung.sambung

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.system.ErrnoException
import android.system.OsConstants
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Memilih berkas untuk diunggah lewat pemilih dokumen sistem, lalu menyalinnya
 * ke cache sedikit demi sedikit. Paket `file_selector` memuat seluruh isi
 * berkas ke memori, sehingga berkas besar menutup paksa aplikasi.
 */
class FilePicker(private val activity: Activity) {
    private val folder = File(activity.cacheDir, "unggahan")
    private val io = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null

    init {
        // Salinan yang tertinggal bila aplikasi mati di tengah unggahan.
        io.execute { folder.deleteRecursively() }
    }

    @Suppress("DEPRECATION")
    fun pick(result: MethodChannel.Result) {
        if (pending != null) {
            result.success(emptyList<Any>())
            return
        }
        pending = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            }
            activity.startActivityForResult(intent, REQUEST_OPEN_DOCUMENT)
        } catch (e: Exception) {
            pending = null
            result.error("gagal", e.toString(), null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_OPEN_DOCUMENT) return false
        val result = pending ?: return true
        pending = null
        val uris = if (resultCode == Activity.RESULT_OK) chosen(data) else emptyList()
        if (uris.isEmpty()) {
            result.success(emptyList<Any>())
            return true
        }
        io.execute { copyAll(uris, result) }
        return true
    }

    private fun chosen(data: Intent?): List<Uri> {
        val clip = data?.clipData
        val uris = if (clip != null) {
            (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
        } else {
            listOfNotNull(data?.data)
        }
        // Alamat `file://` bisa menunjuk ke berkas milik Sambung sendiri.
        return uris.filter { it.scheme == "content" }
    }

    private fun copyAll(uris: List<Uri>, result: MethodChannel.Result) {
        val made = mutableListOf<File>()
        try {
            val files = uris.map { uri ->
                val target = File(folder, UUID.randomUUID().toString())
                made.add(target)
                target.mkdirs()
                val file = File(target, "isi")
                val input = activity.contentResolver.openInputStream(uri)
                    ?: throw IllegalStateException("Berkas tidak bisa dibuka")
                input.use { from ->
                    FileOutputStream(file).use { to -> from.copyTo(to, BUFFER_SIZE) }
                }
                mapOf("path" to file.path, "name" to nameOf(uri))
            }
            activity.runOnUiThread { result.success(files) }
        } catch (e: Exception) {
            made.forEach { it.deleteRecursively() }
            val code = if (isFull(e)) "penuh" else "gagal"
            activity.runOnUiThread { result.error(code, e.toString(), null) }
        }
    }

    /** Nama dari penyedia berkas tidak bisa dipercaya, jadi tanpa jalur. */
    private fun nameOf(uri: Uri): String {
        val shown = try {
            activity.contentResolver
                .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
        } catch (_: Exception) {
            null
        }
        val name = (shown ?: uri.lastPathSegment ?: "")
            .substringAfterLast('/')
            .filterNot { it.isISOControl() }
            .trim()
        return if (name.isEmpty() || name == "." || name == "..") "file" else name
    }

    private fun isFull(e: Throwable): Boolean =
        generateSequence(e) { it.cause }
            .any { it is ErrnoException && it.errno == OsConstants.ENOSPC }

    private companion object {
        const val REQUEST_OPEN_DOCUMENT = 5052
        const val BUFFER_SIZE = 64 * 1024
    }
}
