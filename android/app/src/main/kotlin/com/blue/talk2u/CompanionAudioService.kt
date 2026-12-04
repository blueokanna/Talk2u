package com.blue.talk2u

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.ResultReceiver

/** Keeps an explicitly started audio session eligible for playback and capture after Home or screen-off. */
class CompanionAudioService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val channel = "companion.audio"
        val title = intent?.getStringExtra("label") ?: "Talk2U"
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(channel, "Talk2U Audio", NotificationManager.IMPORTANCE_LOW))
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP), PendingIntent.FLAG_IMMUTABLE)
        val notification = Notification.Builder(this, channel).setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle("Talk2U").setContentText(title).setContentIntent(open).setOngoing(true).build()
        @Suppress("DEPRECATION")
        val receiver = intent?.getParcelableExtra<ResultReceiver>("started")
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                val microphone = intent?.getBooleanExtra("microphone", false) == true
                val type = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK or
                    (if (microphone) ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE else 0)
                startForeground(7215, notification, type)
            } else startForeground(7215, notification)
            receiver?.send(1, null)
        } catch (e: SecurityException) {
            // Android can revoke while-in-use eligibility between the Activity's
            // request and the Service callback. Report the rejection to Flutter.
            stopSelf(startId)
            receiver?.send(0, null)
        } catch (e: IllegalStateException) {
            stopSelf(startId)
            receiver?.send(0, null)
        }
        return START_NOT_STICKY
    }
}
