package dev.sambung.sambung

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sambung/kunci")
            .setMethodCallHandler(DeviceKeyHandler(this))
        // SLOT-01 saluran layanan
        val sessionChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sambung/sesi")
        sessionChannel.setMethodCallHandler(SessionServiceHandler(this, sessionChannel))
        //
        // SLOT-05 saluran berkas
    }
}
