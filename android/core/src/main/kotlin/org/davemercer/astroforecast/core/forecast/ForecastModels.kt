// android/core/src/main/kotlin/org/davemercer/astroforecast/core/forecast/ForecastModels.kt
//
// Purpose:
//   The forecast's types: hours, nights, night scores, confidence, the best window and tonight's
//   summary.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.forecast

import org.davemercer.astroforecast.core.astronomy.MoonNight
import org.davemercer.astroforecast.core.astronomy.NightWindow
import org.davemercer.astroforecast.core.models.Interval
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.openmeteo.ModelSpread
import org.davemercer.astroforecast.core.openmeteo.WeatherHour
import org.davemercer.astroforecast.core.seeing.LimitingFactor
import org.davemercer.astroforecast.core.seeing.Score
import org.davemercer.astroforecast.core.seeing.SeeingEstimate
import java.time.ZoneId
import java.util.UUID

// Ports of Forecast/{ForecastModels,BestWindow,TonightSummary}.swift via ForecastModels.cs.

/**
 * One dark hour, scored: its weather, seeing, transparency, Sun and Moon, and both scores.
 *
 * @property time The start of the hour.
 * @property weather The hour's forecast weather.
 * @property seeing The hour's seeing estimate.
 * @property transparency The hour's transparency.
 * @property dewRisk Whether dew is likely on optics (`DewModel`).
 * @property sunAltitude The Sun's altitude at the middle of the hour, degrees.
 * @property moonAltitude The Moon's altitude at the middle of the hour, degrees.
 * @property moonIllumination The Moon's illuminated fraction, 0...1.
 * @property planetary The planetary score.
 * @property deepSky The deep-sky score.
 * @property aerosolOpticalDepth Aerosol optical depth (smoke, dust, haze) from CAMS, or null when unavailable.
 */
data class HourForecast(
    val time: Double,
    val weather: WeatherHour,
    val seeing: SeeingEstimate,
    val transparency: Rating,
    val dewRisk: Boolean,
    val sunAltitude: Double,
    val moonAltitude: Double,
    val moonIllumination: Double,
    val planetary: Score,
    val deepSky: Score,
    /** Aerosol optical depth (smoke, dust, haze) from CAMS, or null when unavailable. */
    val aerosolOpticalDepth: Double? = null,
)

/** How much to trust a forecast: normal, or low (the models disagree, or the data is far out or incomplete). */
enum class Confidence {
    /** The usual trust. */
    Normal,
    /** The models disagree, or the data is far out or incomplete. */
    Low,
}

/**
 * One of a night's two scores: its rating, the window it comes from, and what limited it.
 *
 * @property rating The night's rating.
 * @property window The hours the rating comes from; null when the night has no score.
 * @property limitingFactor What held the night down.
 */
data class NightScore(val rating: Rating, val window: Interval?, val limitingFactor: LimitingFactor)

/**
 * One night's forecast: its dark window, scored hours, both night scores, confidence and the Moon.
 *
 * @property window The night's noon-to-noon window and its dark hours.
 * @property hours The dark hours that have weather data.
 * @property planetary The night's planetary score.
 * @property deepSky The night's deep-sky score.
 * @property confidence Confidence in the cloud forecast.
 * @property seeingConfidence Confidence in the seeing (low without upper-air data).
 * @property moonIlluminationAtMidnight The Moon's illuminated fraction at local midnight, 0...1.
 * @property moon Moon rises and sets across the whole noon-to-noon window.
 * @property cloudSpread The global models' mean cloud spread over the dark hours, in percentage points
 *     (`ModelSpread`); null when unknown.
 */
data class NightForecast(
    val window: NightWindow,
    /** The dark hours that have weather data. */
    val hours: List<HourForecast>,
    val planetary: NightScore,
    val deepSky: NightScore,
    val confidence: Confidence,
    val seeingConfidence: Confidence,
    val moonIlluminationAtMidnight: Double,
    /** Moon rises and sets across the whole noon-to-noon window. */
    val moon: MoonNight,
    /** The global models' mean cloud spread over the dark hours, in points ([ModelSpread]); null when unknown. */
    val cloudSpread: Double? = null,
) {
    /** Nights are identified by when their window starts. */
    val id: Double get() = window.start

    /** The models disagree enough on cloud that the night is low confidence. */
    val modelsDisagree: Boolean get() = (cloudSpread ?: 0.0) >= ModelSpread.DISAGREEMENT

    companion object {
        /**
         * The selected night if it is listed and has dark hours, else tonight, or the first night with dark hours when
         * tonight has none. Null when no night has dark hours.
         *
         * @param selected The selected night's id (its window start), or null.
         * @param nights The nights, earliest first.
         * @return The night to show, or null.
         */
        fun defaultNight(selected: Double?, nights: List<NightForecast>): NightForecast? {
            val selectable = nights.filter { it.hours.isNotEmpty() }
            return selectable.firstOrNull { it.id == selected } ?: selectable.firstOrNull()
        }
    }
}

/** Window-finding over a chronological series of hourly ratings. */
object BestWindow {
    /** One hour in seconds: hours this far apart are consecutive. */
    private const val HOUR = 3600.0

    /**
     * The best contiguous run of hours: the highest rating reached by a run of at least two hours, taking the longest
     * such run (earliest on a tie). With no 2-hour run, the best single hour. Runs are only considered down to one
     * step below the best single hour. Input must be in chronological order.
     *
     * @param hours Each hour's start and rating, earliest first.
     * @return The window's rating and span, or null when `hours` is empty.
     */
    fun find(hours: List<Pair<Double, Rating>>): Pair<Rating, Interval>? {
        if (hours.isEmpty()) return null
        var peak = hours[0]
        for (h in hours.drop(1)) if (h.second > peak.second) peak = h
        val floor = peak.second.shifted(-1)
        for (threshold in Rating.entries.reversed()) {
            if (threshold < floor) break
            var best: Pair<Int, Int>? = null
            for (run in runs(hours, threshold)) if (run.second >= 2 && run.second > (best?.second ?: 0)) best = run
            best?.let { (start, count) -> return threshold to Interval(hours[start].first, hours[start + count - 1].first + HOUR) }
        }
        return peak.second to Interval(peak.first, peak.first + HOUR)
    }

    /**
     * The run of exactly [length] consecutive hours with the highest mean rating (the earliest on a tie), rated by that
     * mean rounded half up. Hours must be one hour apart to be consecutive. Null when no run is that long.
     *
     * @param hours The hours and their ratings, in time order.
     * @param length How many consecutive hours.
     * @return The run's mean rating and its span, or null when no run is that long.
     */
    fun bestAverage(hours: List<Pair<Double, Rating>>, length: Int): Pair<Rating, Interval>? {
        if (length < 1) return null
        var best: Pair<Int, Int>? = null // total, start
        var runStart = 0
        for (index in hours.indices) {
            if (index > 0 && hours[index].first - hours[index - 1].first != HOUR) runStart = index
            val start = index - length + 1
            if (start < runStart) continue
            var total = 0
            for (i in start..index) total += hours[i].second.value
            if (total > (best?.first ?: Int.MIN_VALUE)) best = total to start
        }
        val (total, start) = best ?: return null
        return Rating.clamping(total.toDouble() / length) to Interval(hours[start].first, hours[start + length - 1].first + HOUR)
    }

    /**
     * The runs of consecutive hours rated at least `threshold`.
     *
     * @param hours The hours and their ratings, in time order.
     * @param threshold The lowest rating counted.
     * @return Each run's first index and length.
     */
    private fun runs(hours: List<Pair<Double, Rating>>, threshold: Rating): List<Pair<Int, Int>> {
        val result = mutableListOf<Pair<Int, Int>>()
        var start: Int? = null
        for (index in hours.indices) {
            val qualifies = hours[index].second >= threshold
            val continues = index > 0 && hours[index].first - hours[index - 1].first == HOUR
            if (qualifies) {
                if (start == null || !continues) {
                    start?.let { result.add(it to index - it) }
                    start = index
                }
            } else if (start != null) {
                result.add(start to index - start)
                start = null
            }
        }
        start?.let { result.add(it to hours.size - it) }
        return result
    }
}

/**
 * What a glance surface shows: tonight's night, the two after it, and how fresh the data is.
 *
 * @property placeId The place's id.
 * @property placeName The place's name.
 * @property timeZone The place's time zone.
 * @property night Tonight (or the first night with dark hours).
 * @property laterNights Every night after `night`, so `advanced()` can still show two.
 * @property fetchedAt When the forecast was fetched.
 * @property isStale True when a fetch failed and the data is older than `staleAfter`.
 */
data class TonightSummary(
    val placeId: UUID,
    val placeName: String,
    val timeZone: ZoneId,
    val night: NightForecast,
    /** Every night after [night], so [advanced] can still show two. */
    val laterNights: List<NightForecast>,
    val fetchedAt: Double,
    val isStale: Boolean,
) {
    /** The (at most two) nights after [night]. */
    val nextNights: List<NightForecast> get() = laterNights.take(2)

    /**
     * Once this night is over: the next night with dark hours becomes tonight, keeping fetch time and freshness.
     *
     * @return The next night's summary, or null.
     */
    fun advanced(): TonightSummary? {
        val next = laterNights.firstOrNull { it.hours.isNotEmpty() } ?: return null
        return copy(night = next, laterNights = laterNights.dropWhile { it.id != next.id }.drop(1))
    }

    /**
     * The same summary, shown as stale.
     *
     * @return A copy with `isStale` set.
     */
    fun markedStale(): TonightSummary = copy(isStale = true)

    companion object {
        /** Cached data older than this, after a failed fetch, counts as stale. */
        const val STALE_AFTER = 6.0 * 3600

        /**
         * Picks tonight with the app's rule ([NightForecast.defaultNight]); null when no night has dark hours.
         *
         * @param place The place.
         * @param nights The nights, earliest first.
         * @param fetchedAt When the forecast was fetched.
         * @param fetchFailed Whether the latest fetch failed (the forecast turns stale 6 hours after it was
         *     fetched).
         * @param now The current time.
         * @return Tonight's summary, or null when no night has dark hours.
         */
        fun make(place: Place, nights: List<NightForecast>, fetchedAt: Double, fetchFailed: Boolean, now: Double): TonightSummary? {
            val night = NightForecast.defaultNight(null, nights) ?: return null
            val following = nights.dropWhile { it.id != night.id }.drop(1)
            return TonightSummary(place.id, place.name, night.window.timeZone, night, following, fetchedAt, fetchFailed && now - fetchedAt > STALE_AFTER)
        }
    }
}
