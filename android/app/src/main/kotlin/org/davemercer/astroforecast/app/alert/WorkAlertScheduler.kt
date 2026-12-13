// android/app/src/main/kotlin/org/davemercer/astroforecast/app/alert/WorkAlertScheduler.kt
//
// Purpose:
//   Schedules the evening check with WorkManager: one pending run at a time, kept across reboots.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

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
 *
 * @param context Any context; the application context is used.
 */
class WorkAlertScheduler(context: Context) : AlertScheduler {
    /** The app's WorkManager. */
    private val work = WorkManager.getInstance(context.applicationContext)

    /**
     * Queues the check at a time, on a network, treating a pending check as [policy] says.
     * one.
     *
     * @param atEpochSeconds When to run, Unix seconds.
     * @param policy How a pending or running check is treated.
     */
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

    /** Cancels the pending check. */
    override fun cancel() {
        work.cancelUniqueWork(NAME)
    }

    companion object {
        /** The unique work's name. */
        const val NAME = "evening-check"
    }
}
