// android/core/src/main/kotlin/org/davemercer/astroforecast/core/seeing/SeeingModel.kt
//
// Purpose:
//   The seeing, transparency and dew models.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.seeing

import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.openmeteo.LevelData
import org.davemercer.astroforecast.core.openmeteo.PressureLevel
import org.davemercer.astroforecast.core.openmeteo.WeatherHour
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

// Ports of Seeing/{SeeingModel,TransparencyModel,DewModel}.swift via SeeingModel.cs. See docs/seeing-algorithm.md.

/** A term of the seeing penalty. */
enum class SeeingTerm {
    /** The jet-stream speed. */
    JetStream,
    /** Wind shear between altitude layers. */
    Shear,
    /** Surface gusts. */
    Gusts,
    /** How fast the air cools. */
    Cooling,
}

/**
 * Seeing for one hour: rating, expected disc in arcseconds, and the inputs that explain it.
 *
 * @property rating The seeing rating.
 * @property arcsecondsMin The expected star disc's lower bound, arcseconds.
 * @property arcsecondsMax Its upper bound, arcseconds.
 * @property jetStreamSpeed Strongest wind over 300/250/200 hPa, m/s.
 * @property maxShear Largest lapse-weighted vector shear between adjacent levels, m/s per km.
 * @property largestPenalty The term with the largest penalty; null when no term costs anything.
 * @property windGusts 10 m wind gusts, m/s.
 */
data class SeeingEstimate(
    val rating: Rating,
    val arcsecondsMin: Double,
    val arcsecondsMax: Double,
    /** Strongest wind over 300/250/200 hPa, m/s. */
    val jetStreamSpeed: Double?,
    /** Largest lapse-weighted vector shear between adjacent levels, m/s per km. */
    val maxShear: Double?,
    /** The term with the largest penalty; null when no term costs anything. */
    val largestPenalty: SeeingTerm? = null,
    /** 10 m wind gusts, m/s. */
    val windGusts: Double? = null,
)

/** Heuristic seeing model (v2 coefficients). */
object SeeingModel {
    /** The coefficient set's version (see docs/seeing-algorithm.md); bump it when the coefficients change. */
    const val VERSION = 2

    /** The levels whose wind shear is weighed, from the ground up. */
    private val SHEAR_LEVELS = listOf(
        PressureLevel.HPa850, PressureLevel.HPa700, PressureLevel.HPa500,
        PressureLevel.HPa300, PressureLevel.HPa250, PressureLevel.HPa200,
    )
    /** The levels where the jet stream is read. */
    private val JET_LEVELS = listOf(PressureLevel.HPa300, PressureLevel.HPa250, PressureLevel.HPa200)

    /**
     * Estimates an hour's seeing: 5 minus the jet, shear, gust and cooling penalties. Without upper-air data the
     * rating is capped at Fair.
     *
     * @param hour The hour's weather.
     * @param previous The hour before, for the cooling term; null for the first hour.
     * @return The estimate.
     */
    fun estimate(hour: WeatherHour, previous: WeatherHour?): SeeingEstimate {
        val hasUpperAir = hour.levels.keys.any { it.hPa < PressureLevel.HPa850.hPa }
        var jet: Double? = null
        var maxShear: Double? = null
        // In tie-break order: on equal penalties the first term is named.
        val terms = mutableListOf<Pair<SeeingTerm, Double>>()
        if (hasUpperAir) {
            jet = JET_LEVELS.mapNotNull { hour.levels[it]?.windSpeed }.maxOrNull()
            maxShear = maxShearOf(hour)
            jet?.let { terms.add(SeeingTerm.JetStream to clamp((it - 25) / 15, 0.0, 2.5)) }
            maxShear?.let { terms.add(SeeingTerm.Shear to clamp((it - 8.5) / 4, 0.0, 1.5)) }
        }
        terms.add(SeeingTerm.Gusts to clamp((hour.windGusts10m - 5) / 5, 0.0, 1.0))
        if (previous != null && previous.temperature - hour.temperature > 2) terms.add(SeeingTerm.Cooling to 0.5)

        val penalty = terms.fold(0.0) { sum, term -> sum + term.second }
        var largest: Pair<SeeingTerm, Double>? = null
        for (term in terms) if (term.second > (largest?.second ?: 0.0)) largest = term

        var rating = Rating.clamping(5 - penalty)
        if (!hasUpperAir && rating > Rating.Fair) rating = Rating.Fair
        val (low, high) = arcseconds(rating)
        return SeeingEstimate(rating, low, high, jet, maxShear, largest?.first, hour.windGusts10m)
    }

    /**
     * The largest lapse-weighted vector wind shear between adjacent levels.
     *
     * @param hour The hour.
     * @return The shear, m/s per km, or null with fewer than two levels.
     */
    private fun maxShearOf(hour: WeatherHour): Double? {
        val present = SHEAR_LEVELS.mapNotNull { hour.levels[it] }
        var best: Double? = null
        for (i in 1 until present.size) {
            val lower = present[i - 1]
            val upper = present[i]
            val dz = (upper.geopotentialHeight - lower.geopotentialHeight) / 1000
            if (!(dz > 0)) continue
            val (u1, v1) = components(lower)
            val (u2, v2) = components(upper)
            val shear = sqrt((u2 - u1) * (u2 - u1) + (v2 - v1) * (v2 - v1)) / dz
            val lapse = -(upper.temperature - lower.temperature) / dz
            val weighted = shear * (if (lapse < 4) 1.25 else 1.0)
            best = max(best ?: weighted, weighted)
        }
        return best
    }

    /**
     * Meteorological convention: direction is where the wind blows from.
     *
     * @param level The level's wind speed and direction.
     * @return The eastward (u) and northward (v) wind components, m/s.
     */
    private fun components(level: LevelData): Pair<Double, Double> {
        val rad = level.windDirection * PI / 180
        return -level.windSpeed * sin(rad) to -level.windSpeed * cos(rad)
    }

    /**
     * The typical seeing disc for a rating.
     *
     * @param rating The seeing rating.
     * @return The arcsecond range shown for it.
     */
    private fun arcseconds(rating: Rating): Pair<Double, Double> = when (rating) {
        Rating.Excellent -> 0.5 to 1.0
        Rating.Good -> 1.0 to 1.5
        Rating.Fair -> 1.5 to 2.5
        Rating.Poor -> 2.5 to 4.0
        Rating.Bad -> 4.0 to 6.0
    }

    /**
     * Swift's `min(hi, max(lo, x))`, which passes NaN through like Swift does.
     *
     * @param x The value.
     * @param lo The lowest result.
     * @param hi The highest result.
     * @return `x` clamped to `lo...hi`.
     */
    internal fun clamp(x: Double, lo: Double, hi: Double): Double = min(hi, max(lo, x))
}

/** v1 heuristic sky-transparency model: humidity, high cloud, aerosols and visibility. */
object TransparencyModel {
    /** The levels whose relative humidity sets transparency. */
    private val HUMIDITY_LEVELS = listOf(PressureLevel.HPa850, PressureLevel.HPa700, PressureLevel.HPa500)

    /**
     * Rates the hour's transparency by starting at 5 and subtracting penalties.
     *
     * @param hour The hour's weather: humidity aloft, high cloud (%) and visibility (m).
     * @param aerosolOpticalDepth Aerosol optical depth at 550 nm, or null when not available.
     * @return The transparency rating.
     */
    fun rating(hour: WeatherHour, aerosolOpticalDepth: Double?): Rating {
        var penalty = 0.0
        val humidities = HUMIDITY_LEVELS.mapNotNull { hour.levels[it]?.relativeHumidity }
        if (humidities.isNotEmpty()) {
            val meanRh = humidities.fold(0.0) { a, b -> a + b } / humidities.size
            penalty += SeeingModel.clamp((meanRh - 40) / 25, 0.0, 2.0)
        }
        penalty += SeeingModel.clamp(hour.cloudCoverHigh / 40, 0.0, 1.5)
        aerosolOpticalDepth?.let { penalty += SeeingModel.clamp((it - 0.1) / 0.15, 0.0, 1.5) }
        if ((hour.visibility ?: Double.POSITIVE_INFINITY) < 10_000) penalty += 0.5
        return Rating.clamping(5 - penalty)
    }
}

/** Decides whether dew is likely to form on optics in a given hour. */
object DewModel {
    /**
     * Dew is likely when the air is near saturation and there is little wind.
     *
     * @param hour The hour's weather (temperature and dew point in °C, wind at 10 m in m/s).
     * @return True when the temperature is within 2.5 °C of the dew point and the wind is under 3 m/s.
     */
    fun isRisk(hour: WeatherHour): Boolean = hour.temperature - hour.dewPoint <= 2.5 && hour.windSpeed10m < 3
}
