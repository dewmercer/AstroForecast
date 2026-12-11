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
 */
class EveningWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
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
