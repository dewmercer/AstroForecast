// android/app/src/main/kotlin/org/davemercer/astroforecast/app/widget/Widgets.kt
//
// Purpose:
//   The Glance Home Screen widgets (Tonight and Nights), their receivers and their layouts.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.widget

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.glance.currentState
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import org.davemercer.astroforecast.app.MainActivity
import org.davemercer.astroforecast.app.ui.theme.RatingColors

/** Tonight at one place: both ratings in their colours. Tapping opens tonight. */
class TonightWidget : GlanceAppWidget() {
    /**
     * Loads tonight for the widget and shows it, reloading when a refresh bumps the widget's version.
     *
     * @param context The widget's context.
     * @param id The widget's Glance id.
     */
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val appWidgetId = GlanceAppWidgetManager(context).getAppWidgetId(id)
        val initial = WidgetData.load(context, appWidgetId, count = 1)
        val initialVersion = WidgetUpdates.version(context, id)
        provideContent {
            // A refresh bumps the version in the widget's state; reload then (the session outlives one update).
            val version = currentState(WidgetUpdates.VERSION) ?: 0
            val content by produceState(initial, version) {
                if (version != initialVersion) value = WidgetData.load(context, appWidgetId, count = 1)
            }
            GlanceTheme { Tonight(context, content) }
        }
    }
}

/** Tonight and the next two nights, side by side. Tapping a night opens it. */
class NightsWidget : GlanceAppWidget() {
    /**
     * Loads three nights for the widget and shows them, reloading when a refresh bumps the widget's version.
     *
     * @param context The widget's context.
     * @param id The widget's Glance id.
     */
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val appWidgetId = GlanceAppWidgetManager(context).getAppWidgetId(id)
        val initial = WidgetData.load(context, appWidgetId, count = 3)
        val initialVersion = WidgetUpdates.version(context, id)
        provideContent {
            // A refresh bumps the version in the widget's state; reload then (the session outlives one update).
            val version = currentState(WidgetUpdates.VERSION) ?: 0
            val content by produceState(initial, version) {
                if (version != initialVersion) value = WidgetData.load(context, appWidgetId, count = 3)
            }
            GlanceTheme { Nights(context, content) }
        }
    }
}

/** Receives the Tonight widget's broadcasts. */
class TonightWidgetReceiver : GlanceAppWidgetReceiver() {
    /**
     * Schedules the periodic refresh when the first widget is added.
     *
     * @param context The receiver's context.
     */
    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        WidgetRefreshWorker.schedulePeriodic(context)
    }

    /** The Tonight widget. */
    override val glanceAppWidget: GlanceAppWidget = TonightWidget()

    /**
     * Forgets the removed widgets' place choices.
     *
     * @param context The receiver's context.
     * @param appWidgetIds The removed widgets' ids.
     */
    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        appWidgetIds.forEach { WidgetData.forget(context, it) }
    }
}

/** Receives the Nights widget's broadcasts. */
class NightsWidgetReceiver : GlanceAppWidgetReceiver() {
    /**
     * Schedules the periodic refresh when the first widget is added.
     *
     * @param context The receiver's context.
     */
    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        WidgetRefreshWorker.schedulePeriodic(context)
    }

    /** The Nights widget. */
    override val glanceAppWidget: GlanceAppWidget = NightsWidget()

    /**
     * Forgets the removed widgets' place choices.
     *
     * @param context The receiver's context.
     * @param appWidgetIds The removed widgets' ids.
     */
    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        appWidgetIds.forEach { WidgetData.forget(context, it) }
    }
}

/**
 * The tap action: opens the app at a night link, or just opens the app.
 *
 * @param context The widget's context.
 * @param link The night link, or null.
 * @return The action.
 */
private fun open(context: Context, link: String?) = actionStartActivity(
    Intent(context, MainActivity::class.java).apply {
        if (link != null) {
            action = Intent.ACTION_VIEW
            data = Uri.parse(link)
        }
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    },
)

/**
 * The widget's background, rounded, opening [link] when tapped.
 *
 * @param context The widget's context.
 * @param link The night link, or null.
 * @param content What it shows.
 */
@Composable
private fun Frame(context: Context, link: String?, content: @Composable () -> Unit) {
    Column(
        GlanceModifier
            .fillMaxSize()
            .appWidgetBackground()
            .background(GlanceTheme.colors.widgetBackground)
            .cornerRadius(16.dp)
            .padding(12.dp)
            .clickable(open(context, link)),
    ) { content() }
}

/**
 * Tonight's widget: the place, the day and both scores, or a message.
 *
 * @param context The widget's context.
 * @param content What to show.
 */
@Composable
private fun Tonight(context: Context, content: WidgetContent) {
    val night = content.nights.firstOrNull()
    Frame(context, night?.link) {
        Text(content.placeName ?: "", maxLines = 1, style = TextStyle(color = GlanceTheme.colors.onSurface, fontWeight = FontWeight.Bold, fontSize = 14.sp))
        if (night == null) {
            Message(content.message)
            return@Frame
        }
        Text(night.day, style = TextStyle(color = GlanceTheme.colors.onSurfaceVariant, fontSize = 12.sp))
        Spacer(GlanceModifier.height(8.dp))
        Score(content.planetaryName, night.planetary, night.planetaryLabel)
        Spacer(GlanceModifier.height(6.dp))
        Score(content.deepSkyName, night.deepSky, night.deepSkyLabel)
    }
}

/**
 * The Nights widget: the place and up to three nights' scores side by side, or a message.
 *
 * @param context The widget's context.
 * @param content What to show.
 */
@Composable
private fun Nights(context: Context, content: WidgetContent) {
    Frame(context, content.nights.firstOrNull()?.link) {
        Text(content.placeName ?: "", maxLines = 1, style = TextStyle(color = GlanceTheme.colors.onSurface, fontWeight = FontWeight.Bold, fontSize = 14.sp))
        if (content.nights.isEmpty()) {
            Message(content.message)
            return@Frame
        }
        Spacer(GlanceModifier.height(8.dp))
        Row(GlanceModifier.fillMaxSize()) {
            content.nights.forEach { night ->
                Column(GlanceModifier.defaultWeight().clickable(open(context, night.link))) {
                    Text(night.day, maxLines = 1, style = TextStyle(color = GlanceTheme.colors.onSurfaceVariant, fontSize = 12.sp))
                    Spacer(GlanceModifier.height(6.dp))
                    Score(content.planetaryName, night.planetary, night.planetaryLabel)
                    Spacer(GlanceModifier.height(6.dp))
                    Score(content.deepSkyName, night.deepSky, night.deepSkyLabel)
                }
            }
        }
    }
}

/**
 * A message in place of the nights, e.g. no forecast.
 *
 * @param message The message, or null for none.
 */
@Composable
private fun Message(message: String?) {
    Spacer(GlanceModifier.height(8.dp))
    Text(message ?: "", style = TextStyle(color = GlanceTheme.colors.onSurfaceVariant, fontSize = 12.sp))
}

/**
 * "Planetary" over a coloured dot and "Good".
 *
 * @param name The score's name.
 * @param rating The rating.
 * @param label The rating's label.
 */
@Composable
private fun Score(name: String, rating: Int?, label: String) {
    Column {
        Text(name, maxLines = 1, style = TextStyle(color = GlanceTheme.colors.onSurfaceVariant, fontSize = 11.sp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            val color = rating?.let { RatingColors.of(it) } ?: Color.Gray
            androidx.glance.layout.Box(GlanceModifier.size(10.dp).cornerRadius(5.dp).background(ColorProvider(color))) {}
            Spacer(GlanceModifier.width(6.dp))
            Text(label, maxLines = 1, style = TextStyle(color = GlanceTheme.colors.onSurface, fontWeight = FontWeight.Medium, fontSize = 14.sp))
        }
    }
}
