package io.github.sandirizqi.terestria.rawgnss

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import io.github.sandirizqi.terestria.MainActivity
import io.github.sandirizqi.terestria.R

/**
 * Menjaga Phone RTK tetap menerima data mentah saat layar mati atau app
 * ditinggalkan: Android menghentikannya untuk app tanpa foreground service
 * lokasi. Mesinnya sendiri tetap di proses app ([RtkEngine]); service ini hanya
 * notifikasi + wake lock. Berapa lama dijaga ditentukan Dart
 * (PhoneRtkController).
 */
class PhoneRtkService : Service() {

    companion object {
        private const val TAG = "PhoneRtkService"
        private const val CHANNEL = "phone_rtk"
        private const val ID = 7731
        private const val REMINDER_CHANNEL = "phone_rtk_reminder"
        private const val REMINDER_ID = 7732
        private const val ACTION_STOP = "io.github.sandirizqi.terestria.PHONE_RTK_STOP"

        /**
         * false bila Android menolak: Android 12+ melarang memulai dari latar
         * belakang. Phone RTK tetap jalan selama app terbuka.
         */
        fun start(context: Context): Boolean = try {
            val i = Intent(context, PhoneRtkService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(i)
            else context.startService(i)
            true
        } catch (t: Throwable) {
            Log.w(TAG, "Phone RTK cannot run in the background: ${t.message}")
            false
        }

        /**
         * Tombol "Turn off" di notifikasi; diisi plugin, yang menghentikan mesin
         * langsung (tidak bergantung pada Dart).
         */
        @Volatile var onTurnOff: (() -> Unit)? = null

        @Volatile private var running: PhoneRtkService? = null

        /** Notifikasi terpisah agar berbunyi sekali; diam bila service mati. */
        fun remindStillOn(context: Context) {
            running?.remind()
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, PhoneRtkService::class.java))
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            onTurnOff?.invoke()
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            } else {
                startForeground(ID, notification())
            }
        } catch (t: Throwable) {
            Log.w(TAG, "Foreground service refused: ${t.message}")
            stopSelf()
            return START_NOT_STICKY
        }
        running = this
        // App dibuka lagi: peringatannya tidak berlaku.
        notifications().cancel(REMINDER_ID)
        if (wakeLock == null) {
            wakeLock = (getSystemService(POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "terestria:phone-rtk")
                .apply { setReferenceCounted(false); acquire() }
        }
        return START_NOT_STICKY
    }

    /** App ditutup dari daftar recents: jangan tinggalkan GPS menyala. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
    }

    override fun onDestroy() {
        running = null
        notifications().cancel(REMINDER_ID)
        wakeLock?.release()
        wakeLock = null
        super.onDestroy()
    }

    private fun notifications() =
        getSystemService(NOTIFICATION_SERVICE) as NotificationManager

    private fun notification(): Notification =
        builder(CHANNEL, "Phone RTK", NotificationManager.IMPORTANCE_LOW)
            .setContentTitle("Phone RTK is running")
            .setContentText("Receiving satellite signals and corrections")
            .setOngoing(true)
            .build()

    private fun remind() {
        notifications().notify(
            REMINDER_ID,
            builder(REMINDER_CHANNEL, "Phone RTK reminder", NotificationManager.IMPORTANCE_DEFAULT)
                .setContentTitle("Phone RTK is still on")
                .setContentText("It uses battery. Turn it off if you are done.")
                .setAutoCancel(true)
                .build())
    }

    private fun builder(channel: String, name: String, importance: Int): Notification.Builder {
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications().createNotificationChannel(NotificationChannel(channel, name, importance))
            Notification.Builder(this, channel)
        } else {
            @Suppress("DEPRECATION") Notification.Builder(this)
        }
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(
            this, 1, Intent(this, PhoneRtkService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE)
        return b.setSmallIcon(R.drawable.ic_stat_edit_location)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null as android.graphics.drawable.Icon?, "Turn off", stop).build())
    }
}
