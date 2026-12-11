package org.davemercer.astroforecast.app.alert

import android.content.Context
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import org.davemercer.astroforecast.viewmodels.AlertScheduler
import org.davemercer.astroforecast.viewmodels.SchedulePolicy
import java.util.concurrent.TimeUnit
import kotlin.math.max

/**
 * Runs [EveningWorker] once at the alert time, when there's a network. Each run queues the next after itself, so one
 * piece of work is pending at a time; WorkManager keeps it across reboots.
 */
class WorkAlertScheduler(context: Context) : AlertScheduler {
    private val work = WorkManager.getInstance(context.applicationContext)

    override fun schedule(atEpochSeconds: Double, policy: SchedulePolicy) {
        val delay = max(0L, (atEpochSeconds * 1000).toLong() - System.currentTimeMillis())
        val request = OneTimeWorkRequestBuilder<EveningWorker>()
            .setInitialDelay(delay, TimeUnit.MILLISECONDS)
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
            .build()
        val existing = when (policy) {
            SchedulePolicy.Keep -> ExistingWorkPolicy.KEEP
            SchedulePolicy.Replace -> ExistingWorkPolicy.REPLACE
            SchedulePolicy.AfterCurrent -> ExistingWorkPolicy.APPEND_OR_REPLACE
        }
        work.enqueueUniqueWork(NAME, existing, request)
    }

    override fun cancel() {
        work.cancelUniqueWork(NAME)
    }

    companion object {
        const val NAME = "evening-check"
    }
}
