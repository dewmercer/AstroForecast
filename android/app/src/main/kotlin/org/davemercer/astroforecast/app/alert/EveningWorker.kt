// android/app/src/main/kotlin/org/davemercer/astroforecast/app/alert/EveningWorker.kt
//
// Purpose:
//   The WorkManager worker that runs the evening check at the alert time, posts any alerts and
//   schedules the next run.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.alert

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import org.davemercer.astroforecast.app.AppGraph
import org.davemercer.astroforecast.viewmodels.AlertSettingsViewModel
import org.davemercer.astroforecast.viewmodels.EveningCheck
import org.davemercer.astroforecast.viewmodels.SchedulePolicy
import kotlin.coroutines.cancellation.CancellationException

/**
 * The evening check, at the alert time: tonight's forecast for the alert's place, a notification when it's good
 * enough (and for the week's best night, when asked), then the next day's run.
 *
 * @param context The worker's context.
 * @param params The work's parameters.
 */
class EveningWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    /**
     * Runs the check, posts any alerts, then schedules the next run; a failed check still schedules it.
     *
     * @return Success.
     * @throws CancellationException The work was stopped or replaced.
     */
    override suspend fun doWork(): Result {
        val graph = AppGraph.of(applicationContext)
        val display = graph.display()
        try {
            val alerts = EveningCheck(graph.client, graph.store, graph.strings, display).run()
            alerts.forEach { AlertNotifications.post(applicationContext, graph, it) }
        } catch (e: CancellationException) {
            // Stopped by the system (WorkManager runs it again) or replaced by a settings change (which scheduled
            // the next run): either way, don't schedule tomorrow from here.
            throw e
        } catch (e: Exception) {
            // A failed check still schedules tomorrow's.
        }
        AlertSettingsViewModel(graph.store, graph.scheduler, graph.strings, display).sync(SchedulePolicy.AfterCurrent)
        return Result.success()
    }
}
