// android/core/src/main/kotlin/org/davemercer/astroforecast/core/forecast/ForecastBuilder.kt
//
// Purpose:
//   Builds the forecast: scores each hour, groups the hours into nights and scores each night.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.forecast

import org.davemercer.astroforecast.core.astronomy.Darkness
import org.davemercer.astroforecast.core.astronomy.Lunar
import org.davemercer.astroforecast.core.astronomy.MoonRiseSet
import org.davemercer.astroforecast.core.astronomy.NightCalendar
import org.davemercer.astroforecast.core.astronomy.NightWindow
import org.davemercer.astroforecast.core.astronomy.Solar
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Interval
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.openmeteo.ForecastBundle
import org.davemercer.astroforecast.core.openmeteo.ModelSpread
import org.davemercer.astroforecast.core.openmeteo.WeatherHour
import org.davemercer.astroforecast.core.seeing.DewModel
import org.davemercer.astroforecast.core.seeing.LimitingFactor
import org.davemercer.astroforecast.core.seeing.Score
import org.davemercer.astroforecast.core.seeing.Scoring
import org.davemercer.astroforecast.core.seeing.ScoringOptions
import org.davemercer.astroforecast.core.seeing.SeeingModel
import org.davemercer.astroforecast.core.seeing.TransparencyModel
import java.time.ZoneId
import java.time.ZoneOffset

/** Port of Forecast/ForecastBuilder.swift via ForecastBuilder.cs: scores each dark hour and each night. */
object ForecastBuilder {
    /**
     * The coming nights, each with its scored dark hours and night scores.
     *
     * @param bundle The fetched forecast.
     * @param coordinate The place.
     * @param now The current time; hours that ended over an hour ago are dropped.
     * @param nightCount How many nights to build; seven by default.
     * @param options How hours and nights are scored.
     * @return The nights, earliest first.
     */
    fun build(
        bundle: ForecastBundle,
        coordinate: Coordinate,
        now: Double,
        nightCount: Int = 7,
        options: ScoringOptions = ScoringOptions(),
    ): List<NightForecast> {
        val weatherByTime = HashMap<Double, WeatherHour>()
        for (hour in bundle.weather.hours) weatherByTime.putIfAbsent(hour.time, hour)
        val cutoff = now - 3600
        val windows = upcomingNights(now, nightCount, bundle.weather.timeZone, coordinate)
        return windows.mapIndexed { index, window ->
            val hours = mutableListOf<HourForecast>()
            for (time in window.darkHours) {
                if (time < cutoff) continue
                val weather = weatherByTime[time] ?: continue
                hours.add(hourOf(weather, weatherByTime[time - 3600], bundle.aerosol[time], coordinate, options))
            }
            val spreads = hours.mapNotNull { bundle.cloudSpread[it.time] }
            nightOf(window, hours, index, coordinate, if (spreads.isEmpty()) null else spreads.average(), options.night.normalized())
        }
    }

    /**
     * [count] nights starting with the one still to come or in progress. The block containing [now] is skipped once it
     * is past its midnight with no dark hour left (the midnight check keeps a night without dark hours in the afternoon).
     *
     * @param now The current time, Unix seconds.
     * @param count How many nights.
     * @param timeZone The place's time zone.
     * @param coordinate The place.
     * @return The night windows, earliest first.
     */
    private fun upcomingNights(now: Double, count: Int, timeZone: ZoneId, coordinate: Coordinate): List<NightWindow> {
        val windows = NightCalendar.nights(now, count + 1, timeZone, coordinate)
        if (windows.isEmpty()) return windows
        val first = windows[0]
        val midnight = first.start + (first.end - first.start) / 2
        val isOver = now >= midnight && first.darkHours.none { it >= now }
        return windows.drop(if (isOver) 1 else 0).take(count)
    }

    /**
     * Scores one hour: seeing, transparency, dew, the Sun and Moon, and both scores.
     *
     * @param weather The hour's weather.
     * @param previous The hour before, for the seeing model's cooling term.
     * @param aerosol The hour's AOD, or null.
     * @param coordinate The place.
     * @param options How hours and nights are scored.
     * @return The scored hour.
     */
    private fun hourOf(weather: WeatherHour, previous: WeatherHour?, aerosol: Double?, coordinate: Coordinate, options: ScoringOptions): HourForecast {
        val time = weather.time
        val seeing = SeeingModel.estimate(weather, previous)
        val transparency = TransparencyModel.rating(weather, aerosol)
        val sun = Solar.altitude(time, coordinate)
        val moon = Lunar.altitude(time, coordinate)
        val illumination = Lunar.illumination(time)
        val darkness = Scoring.darkness(sun, moon, illumination, options.ignoreMoon)
        return HourForecast(
            time, weather, seeing, transparency, DewModel.isRisk(weather), sun, moon, illumination,
            Scoring.planetary(weather.cloudCover, sun, seeing, transparency, aerosol),
            Scoring.deepSky(weather.cloudCover, transparency, darkness, aerosol, options.bortle),
            aerosol,
        )
    }

    /**
     * Assembles a night: its dark hours, both scores, the Moon and its confidence.
     *
     * @param window The night.
     * @param hours The night's scored hours.
     * @param index The night's index from tonight (0), which decides its confidence.
     * @param coordinate The place.
     * @param cloudSpread The models' mean cloud spread over its hours, or null.
     * @param rating The rating options (observation windows, twilight and run length).
     * @return The night.
     */
    private fun nightOf(
        window: NightWindow, hours: List<HourForecast>, index: Int, coordinate: Coordinate, cloudSpread: Double?,
        rating: NightRatingOptions,
    ): NightForecast {
        // Later nights are less certain; so is any night the global models disagree on.
        val disagree = (cloudSpread ?: 0.0) >= ModelSpread.DISAGREEMENT
        val deepSky = if (window.darkness == Darkness.None) {
            NightScore(Rating.Bad, null, LimitingFactor.TWILIGHT)
        } else {
            nightScoreOf(hours, rating, NightRatingOptions.DEEP_SKY_TWILIGHT_ALTITUDE, window.timeZone) { it.deepSky }
        }
        val planetary = nightScoreOf(hours, rating, NightRatingOptions.PLANETARY_TWILIGHT_ALTITUDE, window.timeZone) { it.planetary }
        return NightForecast(
            window, hours, planetary, deepSky,
            if (index < 3 && !disagree) Confidence.Normal else Confidence.Low,
            if (index < 2 && !disagree) Confidence.Normal else Confidence.Low,
            Lunar.illumination(window.start + 12 * 3600),
            MoonRiseSet.riseAndSet(Interval(window.start, window.end), coordinate),
            cloudSpread,
        )
    }

    /**
     * The night's score from the hours [options] rate, taking each observation window on its own (the whole night with
     * none) and keeping the best: the highest rating, then the longer best window, then the earlier. Twilight is left
     * out when ignored (the Sun at or above [twilightAltitude]). With one consecutive hour a window's score is its best
     * window ([BestWindow.find]); with more, its best average over that many consecutive hours
     * ([BestWindow.bestAverage]), so a shorter window has none. With no score in any window the night is Bad, limited
     * by twilight when a window had one before twilight was left out, else by having no observing window.
     *
     * @param hours The night's scored hours.
     * @param options How hours and nights are rated; the defaults when null.
     * @param twilightAltitude The Sun altitude from which an hour counts as twilight, degrees.
     * @param zone The zone observation windows are read in; UTC when null.
     * @param score Reads the score being rated from an hour.
     * @return The night's rating, best window and what limits it.
     */
    fun nightScoreOf(
        hours: List<HourForecast>,
        options: NightRatingOptions = NightRatingOptions(),
        twilightAltitude: Double = NightRatingOptions.DEEP_SKY_TWILIGHT_ALTITUDE,
        zone: ZoneId = ZoneOffset.UTC,
        score: (HourForecast) -> Score,
    ): NightScore {
        if (hours.isEmpty()) return NightScore(Rating.Bad, null, LimitingFactor.NONE)
        /**
         * One window's best rating and span.
         *
         * @param rated The window's hours, earliest first.
         * @return The rating and span, or null when it has none.
         */
        fun bestOf(rated: List<HourForecast>): Pair<Rating, Interval>? {
            val series = rated.map { it.time to score(it).rating }
            return if (options.consecutiveHours <= 1) BestWindow.find(series) else BestWindow.bestAverage(series, options.consecutiveHours)
        }
        val windows = options.hoursByWindow(hours, { it.time }, zone)
        val candidates = windows
            .map { w -> if (options.ignoreTwilight) w.filter { it.sunAltitude < twilightAltitude } else w }
            .mapNotNull(::bestOf)
        if (candidates.isEmpty()) {
            val factor = if (options.ignoreTwilight && windows.any { bestOf(it) != null }) LimitingFactor.TWILIGHT else LimitingFactor.NO_OBSERVING_WINDOW
            return NightScore(Rating.Bad, null, factor)
        }
        var best = candidates[0]
        for (next in candidates.drop(1)) {
            if (next.first != best.first) {
                if (next.first > best.first) best = next
            } else if (next.second.duration != best.second.duration) {
                if (next.second.duration > best.second.duration) best = next
            } else if (next.second.start < best.second.start) {
                best = next
            }
        }
        val inWindow = hours.filter { it.time >= best.second.start && it.time < best.second.end }
        // The best hours: the highest-rated, and of those the clearest, so a clear hour held back by seeing
        // is not reported as the cloud of the rest of a Bad night.
        val top = inWindow.maxOfOrNull { score(it).rating }
        val topHours = inWindow.filter { score(it).rating == top }
        val clearest = topHours.minOfOrNull { it.weather.cloudCover }
        val factors = topHours.filter { it.weather.cloudCover == clearest }.map { score(it).limitingFactor }
        return NightScore(best.first, best.second, mostFrequent(factors))
    }

    /**
     * The most frequent kind of factor, with its most severe value among those hours; ties go to the kind seen
     * first.
     *
     * @param factors The limiting factors of the window's hours.
     * @return The factor to show, or `.none` with no hours.
     */
    private fun mostFrequent(factors: List<LimitingFactor>): LimitingFactor {
        val counts = mutableListOf<Pair<LimitingFactor, Int>>()
        for (factor in factors) {
            val i = counts.indexOfFirst { it.first.kind == factor.kind }
            if (i < 0) {
                counts.add(factor to 1)
                continue
            }
            val entry = counts[i]
            counts[i] = (if (factor.severity > entry.first.severity) factor else entry.first) to entry.second + 1
        }
        var best: Pair<LimitingFactor, Int>? = null
        for (entry in counts) if (entry.second > (best?.second ?: 0)) best = entry
        return best?.first ?: LimitingFactor.NONE
    }
}
