package org.davemercer.astroforecast.app.alert

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import org.davemercer.astroforecast.app.AppGraph
import org.davemercer.astroforecast.app.MainActivity
import org.davemercer.astroforecast.app.R
import org.davemercer.astroforecast.viewmodels.EveningAlert

/** Posts the evening alert on its own channel; tapping it opens the night. */
object AlertNotifications {
    private const val CHANNEL = "evening"

    fun canPost(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    fun createChannel(context: Context, graph: AppGraph) {
        val manager = context.getSystemService(NotificationManager::class.java)
        val text = graph.text()
        manager.createNotificationChannel(NotificationChannel(CHANNEL, text["Evening alert"], NotificationManager.IMPORTANCE_DEFAULT))
    }

    fun post(context: Context, graph: AppGraph, alert: EveningAlert) {
        if (!canPost(context)) return
        createChannel(context, graph)
        val open = Intent(Intent.ACTION_VIEW, Uri.parse(alert.link.toUri()), context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val tap = PendingIntent.getActivity(
            context, alert.nightKey.hashCode(), open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_star)
            .setContentTitle(alert.title)
            .setContentText(alert.body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(alert.body))
            .setContentIntent(tap)
            .setAutoCancel(true)
            .build()
        try {
            NotificationManagerCompat.from(context).notify(alert.nightKey.hashCode(), notification)
        } catch (e: SecurityException) {
            // Permission withdrawn between the check and the post: nothing to show.
        }
    }
}
