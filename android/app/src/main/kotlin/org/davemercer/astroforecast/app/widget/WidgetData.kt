// android/app/src/main/kotlin/org/davemercer/astroforecast/app/widget/WidgetData.kt
//
// Purpose:
//   Each widget's place choice and the forecast content it shows.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.widget

import android.content.Context
import org.davemercer.astroforecast.app.AppGraph
import org.davemercer.astroforecast.core.forecast.ForecastBuilder
import org.davemercer.astroforecast.core.forecast.NightForecast
import org.davemercer.astroforecast.core.seeing.ScoringOptions
import org.davemercer.astroforecast.core.widget.NightLink
import org.davemercer.astroforecast.core.widget.WidgetPlace
import org.davemercer.astroforecast.core.widget.WidgetPlaceChoice
import org.davemercer.astroforecast.viewmodels.Formats
import org.davemercer.astroforecast.viewmodels.ScoreText
import java.util.UUID
import kotlin.coroutines.cancellation.CancellationException

/**
 * One night on a widget: its day, both ratings (1–5, or null without dark hours) and the link that opens it.
 *
 * @property day The night's day, e.g. "Tonight", "This Morning" (from midnight) or "Fri 11".
 * @property planetary The planetary rating, 1–5, or null.
 * @property planetaryLabel The planetary rating's label, e.g. "Good".
 * @property deepSky The deep-sky rating, 1–5, or null.
 * @property deepSkyLabel The deep-sky rating's label.
 * @property link The link that opens the night.
 */
data class WidgetNight(
    val day: String,
    val planetary: Int?,
    val planetaryLabel: String,
    val deepSky: Int?,
    val deepSkyLabel: String,
    val link: String,
)

/**
 * What a widget shows: a place and its nights, or a message when there's nothing to show yet.
 *
 * @property placeName The place's name, or null when there is none.
 * @property planetaryName "Planetary", localized.
 * @property deepSkyName "Deep sky", localized.
 * @property nights The nights, tonight first.
 * @property message The message shown instead of nights, or null.
 */
data class WidgetContent(
    val placeName: String?,
    val planetaryName: String,
    val deepSkyName: String,
    val nights: List<WidgetNight>,
    val message: String?,
)

/** Each widget's place choice (kept per widget id) and the forecast it shows, cache first. */
object WidgetData {
    /** The shared preferences file holding the choices. */
    private const val PREFS = "widgets"
    /** The stored value for "Same as app". */
    private const val SAME = "same"
    /** The stored value for "Current location". */
    private const val CURRENT = "current"

    /**
     * A widget's place choice; "Same as app" when none is stored or it can't be read.
     *
     * @param context Any context.
     * @param appWidgetId The widget's id.
     * @return The choice.
     */
    fun choice(context: Context, appWidgetId: Int): WidgetPlaceChoice =
        when (val value = prefs(context).getString(key(appWidgetId), SAME)) {
            SAME, null -> WidgetPlaceChoice.SameAsApp
            CURRENT -> WidgetPlaceChoice.CurrentLocation
            else -> runCatching { WidgetPlaceChoice.Saved(UUID.fromString(value)) }.getOrDefault(WidgetPlaceChoice.SameAsApp)
        }

    /**
     * Stores a widget's place choice.
     *
     * @param context Any context.
     * @param appWidgetId The widget's id.
     * @param choice The widget's choice.
     */
    fun setChoice(context: Context, appWidgetId: Int, choice: WidgetPlaceChoice) {
        val value = when (choice) {
            WidgetPlaceChoice.SameAsApp -> SAME
            WidgetPlaceChoice.CurrentLocation -> CURRENT
            is WidgetPlaceChoice.Saved -> choice.id.toString()
        }
        prefs(context).edit().putString(key(appWidgetId), value).apply()
    }

    /**
     * Forgets a removed widget's place choice.
     *
     * @param context Any context.
     * @param appWidgetId The widget's id.
     */
    fun forget(context: Context, appWidgetId: Int) = prefs(context).edit().remove(key(appWidgetId)).apply()

    /**
     * The widget's place and up to [count] nights from tonight.
     *
     * @param context The widget's context.
     * @param appWidgetId The widget's id.
     * @param count How many nights.
     * @return What the widget shows.
     * @throws CancellationException When the caller is cancelled.
     */
    suspend fun load(context: Context, appWidgetId: Int, count: Int): WidgetContent {
        val graph = AppGraph.of(context)
        val display = graph.display()
        val text = graph.text()
        val store = graph.store
        val settings = store.settings.value
        val formats = Formats(text, display, settings.clock)
        val scores = ScoreText(text, formats)
        val planetaryName = text["Planetary"]
        val deepSkyName = text["Deep sky"]
        val place = WidgetPlace.resolve(choice(context, appWidgetId), store.current, store.saved, store.selectedPlaceId)
            ?: return WidgetContent(null, planetaryName, deepSkyName, emptyList(), text["Open Astro Forecast to choose a place"])
        val now = System.currentTimeMillis() / 1000.0
        val nights: List<NightForecast> = try {
            val result = graph.client.forecast(place.coordinate, settings.weatherModel, false)
            ForecastBuilder.build(result.bundle, place.coordinate, now, options = ScoringOptions(settings.ignoreMoonForDeepSky, place.bortle, settings.nightRating))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            return WidgetContent(place.name, planetaryName, deepSkyName, emptyList(), text["Couldn’t load the forecast"])
        }
        // Redrawn at midnight at the place, when "Tonight" becomes "This Morning".
        val midnight = nights.firstOrNull()?.window?.midnight
        if (midnight != null && midnight > now) WidgetRefreshWorker.refreshAt(context, appWidgetId, midnight - now)
        val shown = nights.take(count).mapIndexed { i, night ->
            val hasHours = night.hours.isNotEmpty()
            WidgetNight(
                day = when {
                    i > 0 -> formats.day(night.window.eveningDate)
                    night.window.isMorning(now) -> text["This Morning"]
                    else -> text["Tonight"]
                },
                planetary = if (hasHours) night.planetary.rating.value else null,
                planetaryLabel = if (hasHours) scores.ratingLabel(night.planetary.rating) else "–",
                deepSky = if (hasHours) night.deepSky.rating.value else null,
                deepSkyLabel = if (hasHours) scores.ratingLabel(night.deepSky.rating) else "–",
                link = NightLink(place.id, night.window.eveningDate).toUri(),
            )
        }
        return WidgetContent(place.name, planetaryName, deepSkyName, shown, null)
    }

    /**
     * The preferences holding the choices.
     *
     * @param context Any context.
     * @return The preferences.
     */
    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    /**
     * A widget's preference key.
     *
     * @param appWidgetId The widget's id.
     * @return "place-<id>".
     */
    private fun key(appWidgetId: Int) = "place-$appWidgetId"
}
