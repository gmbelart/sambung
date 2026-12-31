package dev.sambung.sambung

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var fileSaver: FileSaver? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sambung/kunci")
            .setMethodCallHandler(DeviceKeyHandler(this))
        // SLOT-01 saluran layanan
        val sessionChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sambung/sesi")
        sessionChannel.setMethodCallHandler(SessionServiceHandler(this, sessionChannel))
        //
        // SLOT-05 saluran berkas
        fileSaver = FileSaver(this).also {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sambung/berkas")
                .setMethodCallHandler(it)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (fileSaver?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }
}
