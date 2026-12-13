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

/** One night on a widget: its day, both ratings (1–5, or null without dark hours) and the link that opens it. */
data class WidgetNight(
    val day: String,
    val planetary: Int?,
    val planetaryLabel: String,
    val deepSky: Int?,
    val deepSkyLabel: String,
    val link: String,
)

/** What a widget shows: a place and its nights, or a message when there's nothing to show yet. */
data class WidgetContent(
    val placeName: String?,
    val planetaryName: String,
    val deepSkyName: String,
    val nights: List<WidgetNight>,
    val message: String?,
)

/** Each widget's place choice (kept per widget id) and the forecast it shows, cache first. */
object WidgetData {
    private const val PREFS = "widgets"
    private const val SAME = "same"
    private const val CURRENT = "current"

    fun choice(context: Context, appWidgetId: Int): WidgetPlaceChoice =
        when (val value = prefs(context).getString(key(appWidgetId), SAME)) {
            SAME, null -> WidgetPlaceChoice.SameAsApp
            CURRENT -> WidgetPlaceChoice.CurrentLocation
            else -> runCatching { WidgetPlaceChoice.Saved(UUID.fromString(value)) }.getOrDefault(WidgetPlaceChoice.SameAsApp)
        }

    fun setChoice(context: Context, appWidgetId: Int, choice: WidgetPlaceChoice) {
        val value = when (choice) {
            WidgetPlaceChoice.SameAsApp -> SAME
            WidgetPlaceChoice.CurrentLocation -> CURRENT
            is WidgetPlaceChoice.Saved -> choice.id.toString()
        }
        prefs(context).edit().putString(key(appWidgetId), value).apply()
    }

    fun forget(context: Context, appWidgetId: Int) = prefs(context).edit().remove(key(appWidgetId)).apply()

    /** The widget's place and up to [count] nights from tonight. */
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
        val shown = nights.take(count).mapIndexed { i, night ->
            val hasHours = night.hours.isNotEmpty()
            WidgetNight(
                day = if (i == 0) text["Tonight"] else formats.day(night.window.eveningDate),
                planetary = if (hasHours) night.planetary.rating.value else null,
                planetaryLabel = if (hasHours) scores.ratingLabel(night.planetary.rating) else "–",
                deepSky = if (hasHours) night.deepSky.rating.value else null,
                deepSkyLabel = if (hasHours) scores.ratingLabel(night.deepSky.rating) else "–",
                link = NightLink(place.id, night.window.eveningDate).toUri(),
            )
        }
        return WidgetContent(place.name, planetaryName, deepSkyName, shown, null)
    }

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private fun key(appWidgetId: Int) = "place-$appWidgetId"
}
