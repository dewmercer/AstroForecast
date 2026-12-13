// android/app/src/main/kotlin/org/davemercer/astroforecast/app/widget/WidgetUpdates.kt
//
// Purpose:
//   Redraws the widgets with fresh data by bumping each widget's version.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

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
    /** The widget-state key holding each widget's version. */
    val VERSION = intPreferencesKey("version")

    /**
     * A widget's current version.
     *
     * @param context Any context.
     * @param id The widget's Glance id.
     * @return The version; 0 before the first refresh.
     */
    suspend fun version(context: Context, id: GlanceId): Int =
        getAppWidgetState<Preferences>(context, PreferencesGlanceStateDefinition, id)[VERSION] ?: 0

    /**
     * Redraws every Tonight and Nights widget.
     *
     * @param context Any context.
     */
    suspend fun refreshAll(context: Context) {
        refresh(context, TonightWidget())
        refresh(context, NightsWidget())
    }

    /**
     * Bumps each of a widget type's versions and updates it.
     *
     * @param context Any context.
     * @param widget The widget type.
     */
    private suspend fun refresh(context: Context, widget: GlanceAppWidget) {
        GlanceAppWidgetManager(context).getGlanceIds(widget.javaClass).forEach { id ->
            updateAppWidgetState(context, id) { it[VERSION] = (it[VERSION] ?: 0) + 1 }
            widget.update(context, id)
        }
    }
}
