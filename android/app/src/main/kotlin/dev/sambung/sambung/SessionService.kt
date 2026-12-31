package dev.sambung.sambung

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Menghubungkan Dart (`MethodChannel("sambung/sesi")`) dengan layanan latar
 * belakang [SessionService].
 */
class SessionServiceHandler(
    private val activity: Activity,
    private val channel: MethodChannel,
) : MethodChannel.MethodCallHandler {
    private val prefs = activity.getSharedPreferences("layanan_sesi", Context.MODE_PRIVATE)
    private val mainHandler = Handler(Looper.getMainLooper())

    init {
        SessionService.onDisconnectAll = {
            mainHandler.post { channel.invokeMethod("disconnectAll", null) }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "update" -> {
                val count = call.argument<Int>("count") ?: 0
                val body = call.argument<String>("body") ?: ""
                val disconnectLabel = call.argument<String>("disconnectLabel") ?: ""
                val channelName = call.argument<String>("channelName") ?: "Sambung"
                update(count, body, disconnectLabel, channelName)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun update(count: Int, body: String, disconnectLabel: String, channelName: String) {
        val context = activity.applicationContext
        if (count <= 0) {
            // Menghentikan layanan sebelum startForeground dipanggil membuat
            // Android menutup paksa aplikasi. Tunggu sampai layanannya mulai.
            if (SessionService.starting) {
                SessionService.stopWhenStarted = true
                return
            }
            SessionService.running = false
            try {
                context.stopService(Intent(context, SessionService::class.java))
            } catch (_: Exception) {
                // Layanan sudah berhenti atau tidak tersedia.
            }
            return
        }

        SessionService.stopWhenStarted = false
        requestNotificationPermissionOnce()

        if (SessionService.running) {
            SessionService.refreshNotification(context, body, disconnectLabel, channelName)
            return
        }

        val intent = Intent(context, SessionService::class.java).apply {
            action = SessionService.ACTION_START
            putExtra(SessionService.EXTRA_BODY, body)
            putExtra(SessionService.EXTRA_DISCONNECT_LABEL, disconnectLabel)
            putExtra(SessionService.EXTRA_CHANNEL_NAME, channelName)
        }
        SessionService.starting = true
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        } catch (_: Exception) {
            SessionService.starting = false
            // Android 12+ menolak startForegroundService dari latar belakang.
            // Jangan sampai memutus sesi atau menutup aplikasi.
        }
    }

    private fun requestNotificationPermissionOnce() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (prefs.getBoolean(ASKED_PERMISSION, false)) return
        prefs.edit().putBoolean(ASKED_PERMISSION, true).apply()
        if (activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        try {
            activity.requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQ_NOTIFICATIONS,
            )
        } catch (_: Exception) {
            // Bila gagal meminta izin, layanan tetap berjalan.
        }
    }

    private companion object {
        const val ASKED_PERMISSION = "izin_notifikasi_diminta"
        const val REQ_NOTIFICATIONS = 1001
    }
}

/**
 * Foreground service bertipe `specialUse` agar sesi SSH tetap hidup saat
 * pengguna berpindah aplikasi atau layar mati. Tidak memakai wakelock.
 */
class SessionService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (intent.action == ACTION_DISCONNECT_ALL) {
            onDisconnectAll?.invoke()
            stopNow()
            return START_NOT_STICKY
        }
        val body = intent.getStringExtra(EXTRA_BODY) ?: ""
        val disconnectLabel = intent.getStringExtra(EXTRA_DISCONNECT_LABEL) ?: ""
        val channelName = intent.getStringExtra(EXTRA_CHANNEL_NAME) ?: "Sambung"
        val notification = buildNotification(this, body, disconnectLabel, channelName)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            running = true
        } catch (_: Exception) {
            running = false
            stopSelf()
        }
        starting = false
        if (stopWhenStarted) stopNow()
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        onDisconnectAll?.invoke()
        stopNow()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }

    private fun stopNow() {
        stopWhenStarted = false
        running = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    companion object {
        const val ACTION_START = "dev.sambung.sambung.SESSION_START"
        const val ACTION_DISCONNECT_ALL = "dev.sambung.sambung.SESSION_DISCONNECT_ALL"
        const val EXTRA_BODY = "body"
        const val EXTRA_DISCONNECT_LABEL = "disconnectLabel"
        const val EXTRA_CHANNEL_NAME = "channelName"

        private const val CHANNEL_ID = "sambung_sesi"
        private const val NOTIFICATION_ID = 101

        @Volatile
        var running: Boolean = false

        /** startForegroundService sudah dipanggil, startForeground belum. */
        @Volatile
        var starting: Boolean = false

        @Volatile
        var stopWhenStarted: Boolean = false

        @Volatile
        var onDisconnectAll: (() -> Unit)? = null

        fun refreshNotification(
            context: Context,
            body: String,
            disconnectLabel: String,
            channelName: String,
        ) {
            try {
                val manager = context.getSystemService(NotificationManager::class.java)
                manager.notify(
                    NOTIFICATION_ID,
                    buildNotification(context, body, disconnectLabel, channelName),
                )
            } catch (_: Exception) {
            }
        }

        private fun buildNotification(
            context: Context,
            body: String,
            disconnectLabel: String,
            channelName: String,
        ): Notification {
            val manager = context.getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    channelName,
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    setShowBadge(false)
                }
                manager.createNotificationChannel(channel)
            }

            val openIntent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val openPending = PendingIntent.getActivity(
                context,
                0,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val disconnectIntent = Intent(context, SessionService::class.java).apply {
                action = ACTION_DISCONNECT_ALL
            }
            val disconnectPending = PendingIntent.getService(
                context,
                1,
                disconnectIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
            builder
                .setSmallIcon(R.mipmap.ic_launcher_monochrome)
                .setContentTitle("Sambung")
                .setContentText(body)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setContentIntent(openPending)

            if (disconnectLabel.isNotEmpty()) {
                val action = Notification.Action.Builder(
                    null as Icon?,
                    disconnectLabel,
                    disconnectPending,
                ).build()
                builder.addAction(action)
            }

            return builder.build()
        }
    }
}
