// android/app/src/main/kotlin/org/davemercer/astroforecast/app/widget/WidgetRefreshWorker.kt
//
// Purpose:
//   The WorkManager worker that redraws the widgets periodically and after the app's data changes.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.widget

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import java.util.concurrent.TimeUnit
import kotlin.math.ceil

/**
 * Redraws both widgets: every 2 hours while there's a widget, at midnight at a widget's place, and soon after the app changes places, settings or
 * its forecast.
 *
 * @param context The worker's context.
 * @param params The work's parameters.
 */
class WidgetRefreshWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    /**
     * Redraws every widget.
     *
     * @return Success.
     */
    override suspend fun doWork(): Result {
        WidgetUpdates.refreshAll(applicationContext)
        return Result.success()
    }

    companion object {
        /** The periodic work's unique name. */
        private const val PERIODIC = "widget-periodic"
        /** The one-off refresh's unique name. */
        private const val NOW = "widget-refresh"
        /** The midnight refresh's unique name, before the widget's id. */
        private const val MIDNIGHT = "widget-midnight-"

        /**
         * Redraws the widgets now (after the app's places, settings or forecast change).
         *
         * @param context Any context.
         */
        fun refreshNow(context: Context) {
            WorkManager.getInstance(context).enqueueUniqueWork(
                NOW, ExistingWorkPolicy.REPLACE,
                OneTimeWorkRequestBuilder<WidgetRefreshWorker>().setInitialDelay(2, TimeUnit.SECONDS).build(),
            )
        }

        /**
         * Redraws the widgets after a delay, replacing the one already set for the same widget. Needs no network: a
         * saved forecast will do. Android may run it a few minutes late while the phone is idle.
         *
         * @param context Any context.
         * @param appWidgetId The widget asking.
         * @param seconds The delay, seconds; more than 0.
         */
        fun refreshAt(context: Context, appWidgetId: Int, seconds: Double) {
            WorkManager.getInstance(context).enqueueUniqueWork(
                MIDNIGHT + appWidgetId, ExistingWorkPolicy.REPLACE,
                // Rounded up, so it never runs just before midnight.
                OneTimeWorkRequestBuilder<WidgetRefreshWorker>().setInitialDelay(ceil(seconds).toLong(), TimeUnit.SECONDS).build(),
            )
        }

        /**
         * Every 2 hours while any widget is on the Home Screen (the forecast cache refreshes hourly).
         *
         * @param context Any context.
         */
        fun schedulePeriodic(context: Context) {
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                PERIODIC, ExistingPeriodicWorkPolicy.KEEP,
                PeriodicWorkRequestBuilder<WidgetRefreshWorker>(2, TimeUnit.HOURS)
                    .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                    .build(),
            )
        }
    }
}
