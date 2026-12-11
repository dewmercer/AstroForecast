package org.davemercer.astroforecast.app.widget

import android.content.Context
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.glance.GlanceId
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.state.getAppWidgetState
import androidx.glance.appwidget.state.updateAppWidgetState
import androidx.glance.state.PreferencesGlanceStateDefinition

/** Redraws widgets with fresh data: bumps each one's version (which its content reloads on), then updates it. */
object WidgetUpdates {
    val VERSION = intPreferencesKey("version")

    suspend fun version(context: Context, id: GlanceId): Int =
        getAppWidgetState<Preferences>(context, PreferencesGlanceStateDefinition, id)[VERSION] ?: 0

    suspend fun refreshAll(context: Context) {
        refresh(context, TonightWidget())
        refresh(context, NightsWidget())
    }

    private suspend fun refresh(context: Context, widget: GlanceAppWidget) {
        GlanceAppWidgetManager(context).getGlanceIds(widget.javaClass).forEach { id ->
            updateAppWidgetState(context, id) { it[VERSION] = (it[VERSION] ?: 0) + 1 }
            widget.update(context, id)
        }
    }
}
