package com.nasirulislam.halal_hisab

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

/**
 * "Use from PC": keeps the app alive in the background, but ONLY while a computer is
 * connected. The Dart side starts this when the first computer connects and stops it
 * when the last one disconnects (or goes quiet), so nothing runs in the background
 * when the PC is not in use.
 *
 * While it runs it shows a small notification ("A computer is connected") with a
 * Disconnect button, and holds a Wi-Fi lock and a light wake lock so the phone keeps
 * answering the computer with the screen off.
 */
class PcService : Service() {
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_DISCONNECT) {
            // Tell the app (the Dart side) to disconnect every computer; it then stops this service.
            FlutterEngineCache.getInstance().get(MainActivity.ENGINE_ID)?.let {
                MethodChannel(it.dartExecutor.binaryMessenger, CHANNEL).invokeMethod("disconnectAll", null)
            }
            stopSelf()
            return START_NOT_STICKY
        }
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: ""
        val action = intent?.getStringExtra(EXTRA_ACTION) ?: "Disconnect"
        val n = notification(text, action)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, n)
        }
        holdLocks()
        // If Android ever kills the app, do not restart this by itself: the PC must pair again.
        return START_NOT_STICKY
    }

    private fun holdLocks() {
        if (wifiLock == null) {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            @Suppress("DEPRECATION")
            val mode = if (Build.VERSION.SDK_INT >= 29) WifiManager.WIFI_MODE_FULL_LOW_LATENCY else WifiManager.WIFI_MODE_FULL_HIGH_PERF
            wifiLock = wm.createWifiLock(mode, "HalalHisab:pc").apply { setReferenceCounted(false); acquire() }
        }
        if (wakeLock == null) {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            // Safety limit; the Dart side stops the service long before this when the PC goes quiet.
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "HalalHisab:pc").apply {
                setReferenceCounted(false)
                acquire(8 * 60 * 60 * 1000L)
            }
        }
    }

    override fun onDestroy() {
        wifiLock?.let { if (it.isHeld) it.release() }
        wakeLock?.let { if (it.isHeld) it.release() }
        wifiLock = null
        wakeLock = null
        super.onDestroy()
    }

    private fun notification(text: String, action: String): Notification {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(NOTIF_CHANNEL) == null) {
            nm.createNotificationChannel(
                NotificationChannel(NOTIF_CHANNEL, "Use from PC", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Shown while a computer is connected"
                    setShowBadge(false)
                }
            )
        }
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val disconnect = PendingIntent.getService(
            this, 1, Intent(this, PcService::class.java).setAction(ACTION_DISCONNECT),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, NOTIF_CHANNEL) else @Suppress("DEPRECATION") Notification.Builder(this)
        return b.setSmallIcon(R.mipmap.ic_launcher_monochrome)
            .setContentTitle(text.ifEmpty { "Halal Hisab: a computer is connected" })
            .setContentText("Halal Hisab")
            .setOngoing(true)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null, action, disconnect).build())
            .build()
    }

    companion object {
        const val CHANNEL = "halal_hisab/pc"
        private const val NOTIF_CHANNEL = "pc_access"
        private const val NOTIFICATION_ID = 4714
        private const val EXTRA_TEXT = "text"
        private const val EXTRA_ACTION = "action"
        private const val ACTION_DISCONNECT = "com.nasirulislam.halal_hisab.PC_DISCONNECT"

        fun start(context: Context, text: String, action: String) {
            val i = Intent(context, PcService::class.java).putExtra(EXTRA_TEXT, text).putExtra(EXTRA_ACTION, action)
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(i) else context.startService(i)
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, PcService::class.java))
        }
    }
}
