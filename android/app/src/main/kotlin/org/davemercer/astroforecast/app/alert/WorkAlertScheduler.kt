package org.davemercer.astroforecast.app.alert

import android.content.Context
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import org.davemercer.astroforecast.viewmodels.AlertScheduler
import java.util.concurrent.TimeUnit
import kotlin.math.max

/**
 * Runs [EveningWorker] once at the alert time, when there's a network. Each run schedules the next, so one piece of
 * work is pending at a time; WorkManager keeps it across reboots.
 */
class WorkAlertScheduler(context: Context) : AlertScheduler {
    private val work = WorkManager.getInstance(context.applicationContext)

    override fun schedule(atEpochSeconds: Double) {
        val delay = max(0L, (atEpochSeconds * 1000).toLong() - System.currentTimeMillis())
        val request = OneTimeWorkRequestBuilder<EveningWorker>()
            .setInitialDelay(delay, TimeUnit.MILLISECONDS)
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
            .build()
        work.enqueueUniqueWork(NAME, ExistingWorkPolicy.REPLACE, request)
    }

    override fun cancel() {
        work.cancelUniqueWork(NAME)
    }

    companion object {
        const val NAME = "evening-check"
    }
}
