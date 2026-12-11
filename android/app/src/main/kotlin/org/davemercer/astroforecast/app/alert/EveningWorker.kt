package org.davemercer.astroforecast.app.alert

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import org.davemercer.astroforecast.app.AppGraph
import org.davemercer.astroforecast.viewmodels.AlertSettingsViewModel
import org.davemercer.astroforecast.viewmodels.EveningCheck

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
        } finally {
            // Tomorrow's run, whatever happened tonight.
            AlertSettingsViewModel(graph.store, graph.scheduler, graph.strings, display).sync()
        }
        return Result.success()
    }
}
