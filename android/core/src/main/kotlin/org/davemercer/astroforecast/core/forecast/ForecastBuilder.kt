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

/** Port of Forecast/ForecastBuilder.swift via ForecastBuilder.cs: scores each dark hour and each night. */
object ForecastBuilder {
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
            nightOf(window, hours, index, coordinate, if (spreads.isEmpty()) null else spreads.average())
        }
    }

    /**
     * [count] nights starting with the one still to come or in progress. The block containing [now] is skipped once it
     * is past its midnight with no dark hour left (the midnight check keeps a night without dark hours in the afternoon).
     */
    private fun upcomingNights(now: Double, count: Int, timeZone: ZoneId, coordinate: Coordinate): List<NightWindow> {
        val windows = NightCalendar.nights(now, count + 1, timeZone, coordinate)
        if (windows.isEmpty()) return windows
        val first = windows[0]
        val midnight = first.start + (first.end - first.start) / 2
        val isOver = now >= midnight && first.darkHours.none { it >= now }
        return windows.drop(if (isOver) 1 else 0).take(count)
    }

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

    private fun nightOf(window: NightWindow, hours: List<HourForecast>, index: Int, coordinate: Coordinate, cloudSpread: Double?): NightForecast {
        // Later nights are less certain; so is any night the global models disagree on.
        val disagree = (cloudSpread ?: 0.0) >= ModelSpread.DISAGREEMENT
        val deepSky = if (window.darkness == Darkness.None) NightScore(Rating.Bad, null, LimitingFactor.TWILIGHT) else nightScoreOf(hours) { it.deepSky }
        return NightForecast(
            window, hours, nightScoreOf(hours) { it.planetary }, deepSky,
            if (index < 3 && !disagree) Confidence.Normal else Confidence.Low,
            if (index < 2 && !disagree) Confidence.Normal else Confidence.Low,
            Lunar.illumination(window.start + 12 * 3600),
            MoonRiseSet.riseAndSet(Interval(window.start, window.end), coordinate),
            cloudSpread,
        )
    }

    fun nightScoreOf(hours: List<HourForecast>, score: (HourForecast) -> Score): NightScore {
        val best = BestWindow.find(hours.map { it.time to score(it).rating }) ?: return NightScore(Rating.Bad, null, LimitingFactor.NONE)
        val factors = hours.filter { it.time >= best.second.start && it.time < best.second.end }.map { score(it).limitingFactor }
        return NightScore(best.first, best.second, mostFrequent(factors))
    }

    /** The most frequent kind of factor, with its most severe value among those hours; ties go to the kind seen first. */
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
