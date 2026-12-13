package org.davemercer.astroforecast.core.seeing

import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.models.roundAwayFromZero

// Port of Seeing/Scoring.swift via Scoring.cs.

enum class FactorKind { Cloud, Seeing, JetStream, Gusts, Cooling, Transparency, Haze, Twilight, Moon, LightPollution, NoObservingWindow, None }

/** Why a score is what it is. [value] is the cloud %, jet or gust m/s, AOD (to 0.1), Moon % or Bortle class; 0 for the other kinds. */
data class LimitingFactor(val kind: FactorKind, val value: Double = 0.0) {
    /** How bad the value is, for comparing hours of the same kind; 0 for kinds without one. */
    val severity: Double get() = value

    /** The parity exporter's form: "cloud:80", "haze:1.2" (Swift's Double description), "seeing", …. */
    val parityString: String
        get() = when (kind) {
            FactorKind.Cloud -> "cloud:${value.toInt()}"
            FactorKind.JetStream -> "jetStream:${value.toInt()}"
            FactorKind.Gusts -> "gusts:${value.toInt()}"
            FactorKind.Moon -> "moon:${value.toInt()}"
            FactorKind.LightPollution -> "lightPollution:${value.toInt()}"
            FactorKind.Haze -> "haze:$value"
            else -> kind.name.replaceFirstChar { it.lowercaseChar() }
        }

    companion object {
        fun cloud(percent: Int) = LimitingFactor(FactorKind.Cloud, percent.toDouble())
        fun jetStream(metersPerSecond: Int) = LimitingFactor(FactorKind.JetStream, metersPerSecond.toDouble())
        /** Surface gusts were the largest seeing penalty; the gust speed, rounded. */
        fun gusts(metersPerSecond: Int) = LimitingFactor(FactorKind.Gusts, metersPerSecond.toDouble())
        /** Smoke or heavy haze capped the score; the aerosol optical depth, rounded to 0.1. */
        fun haze(opticalDepth: Double) = LimitingFactor(FactorKind.Haze, opticalDepth)
        fun moon(illuminationPercent: Int) = LimitingFactor(FactorKind.Moon, illuminationPercent.toDouble())
        /** The place's sky glow capped the deep-sky score; its Bortle class. */
        fun lightPollution(bortle: Int) = LimitingFactor(FactorKind.LightPollution, bortle.toDouble())
        val SEEING = LimitingFactor(FactorKind.Seeing)
        /** A fast surface temperature drop was the largest seeing penalty. */
        val COOLING = LimitingFactor(FactorKind.Cooling)
        val TRANSPARENCY = LimitingFactor(FactorKind.Transparency)
        val TWILIGHT = LimitingFactor(FactorKind.Twilight)
        /** The user's observation windows hold no run of their chosen consecutive hours. */
        val NO_OBSERVING_WINDOW = LimitingFactor(FactorKind.NoObservingWindow)
        val NONE = LimitingFactor(FactorKind.None)
    }
}

data class Score(val rating: Rating, val limitingFactor: LimitingFactor)

/**
 * Choices that change how hours are scored.
 * @property ignoreMoon rate deep-sky darkness by the Sun alone, e.g. for narrowband imaging. Planetary is unaffected.
 * @property bortle the place's Bortle class, which caps deep sky ([Scoring.lightPollutionCap]); null when unknown.
 * @property night which hours rate the night: observation windows, twilight and the run length.
 */
data class ScoringOptions(
    val ignoreMoon: Boolean = false,
    val bortle: Int? = null,
    val night: org.davemercer.astroforecast.core.forecast.NightRatingOptions = org.davemercer.astroforecast.core.forecast.NightRatingOptions(),
)

/** Aerosol optical depth (AOD) thresholds for the smoke and haze caps. */
object AerosolThresholds {
    /** Deep sky is at most Poor from this AOD. */
    const val DEEP_SKY_POOR = 0.5
    /** Deep sky is Bad from this AOD. */
    const val DEEP_SKY_BAD = 1.0
    /** Planetary is at most Poor from this AOD: thick smoke dims and reddens planets. */
    const val PLANETARY_POOR = 1.0

    /** The AOD rounded to 0.1, as the app shows it; caps, shading and the factor all use it. */
    fun displayed(aod: Double): Double = roundAwayFromZero(aod * 10) / 10
}

object Scoring {
    fun cloudCap(totalCloud: Double): Rating = when {
        totalCloud >= 80 -> Rating.Bad
        totalCloud >= 50 -> Rating.Poor
        totalCloud >= 25 -> Rating.Fair
        else -> Rating.Excellent
    }

    /** The best deep-sky rating a sky of this Bortle class allows: Excellent to 3, Good at 4, Fair at 5–6, Poor from 7. */
    fun lightPollutionCap(bortle: Int?): Rating = when {
        bortle == null || bortle <= 3 -> Rating.Excellent
        bortle == 4 -> Rating.Good
        bortle == 5 || bortle == 6 -> Rating.Fair
        else -> Rating.Poor
    }

    fun deepSkyAerosolCap(aod: Double?): Rating {
        if (aod == null) return Rating.Excellent
        val shown = AerosolThresholds.displayed(aod)
        return when {
            shown >= AerosolThresholds.DEEP_SKY_BAD -> Rating.Bad
            shown >= AerosolThresholds.DEEP_SKY_POOR -> Rating.Poor
            else -> Rating.Excellent
        }
    }

    fun planetaryAerosolCap(aod: Double?): Rating =
        if (aod != null && AerosolThresholds.displayed(aod) >= AerosolThresholds.PLANETARY_POOR) Rating.Poor else Rating.Excellent

    /**
     * Darkness from the Sun (twilight band) and, unless [ignoreMoon], the Moon: a Moon above the horizon costs up to
     * four steps by illumination.
     */
    fun darkness(sunAltitude: Double, moonAltitude: Double, moonIllumination: Double, ignoreMoon: Boolean = false): Pair<Rating, LimitingFactor> {
        val sun = when {
            sunAltitude >= -6 -> Rating.Bad
            sunAltitude >= -12 -> Rating.Poor
            sunAltitude >= -18 -> Rating.Fair
            else -> Rating.Excellent
        }
        if (!ignoreMoon && moonAltitude > 0) {
            val penalty = roundAwayFromZero(moonIllumination * 4).toInt()
            val rating = sun.shifted(-penalty)
            if (rating < sun) return rating to LimitingFactor.moon(roundAwayFromZero(moonIllumination * 100).toInt())
        }
        return sun to (if (sun < Rating.Excellent) LimitingFactor.TWILIGHT else LimitingFactor.NONE)
    }

    /** Civil twilight caps planets (Bad at or above −3°, Poor from −6°); thick smoke caps at Poor; seeing is named on a tie. */
    fun planetary(cloud: Double, sunAltitude: Double, seeing: SeeingEstimate, transparency: Rating, aerosolOpticalDepth: Double? = null): Score =
        lowest(
            cloudCap(cloud) to LimitingFactor.cloud(round(cloud)),
            civilTwilightCap(sunAltitude) to LimitingFactor.TWILIGHT,
            seeing.rating to seeingFactor(seeing),
            planetaryAerosolCap(aerosolOpticalDepth) to hazeOf(aerosolOpticalDepth),
            transparency.shifted(1) to LimitingFactor.TRANSPARENCY,
        )

    /**
     * Smoke and haze cap like cloud does; on a tie with haze, cloud is named. The place's Bortle class caps it too,
     * named after the Moon and twilight.
     */
    fun deepSky(
        cloud: Double,
        transparency: Rating,
        darkness: Pair<Rating, LimitingFactor>,
        aerosolOpticalDepth: Double? = null,
        bortle: Int? = null,
    ): Score = lowest(
        cloudCap(cloud) to LimitingFactor.cloud(round(cloud)),
        deepSkyAerosolCap(aerosolOpticalDepth) to hazeOf(aerosolOpticalDepth),
        darkness,
        lightPollutionCap(bortle) to LimitingFactor.lightPollution(bortle ?: 0),
        transparency to LimitingFactor.TRANSPARENCY,
    )

    private fun seeingFactor(seeing: SeeingEstimate): LimitingFactor = when {
        seeing.largestPenalty == SeeingTerm.JetStream && seeing.jetStreamSpeed != null -> LimitingFactor.jetStream(round(seeing.jetStreamSpeed))
        seeing.largestPenalty == SeeingTerm.Gusts && seeing.windGusts != null -> LimitingFactor.gusts(round(seeing.windGusts))
        seeing.largestPenalty == SeeingTerm.Cooling -> LimitingFactor.COOLING
        else -> LimitingFactor.SEEING
    }

    private fun hazeOf(aod: Double?): LimitingFactor = LimitingFactor.haze(AerosolThresholds.displayed(aod ?: 0.0))

    private fun civilTwilightCap(sunAltitude: Double): Rating = when {
        sunAltitude >= -3 -> Rating.Bad
        sunAltitude >= -6 -> Rating.Poor
        else -> Rating.Excellent
    }

    /** Listed in tie-break order: the first lowest term wins. */
    private fun lowest(vararg terms: Pair<Rating, LimitingFactor>): Score {
        var best = terms[0]
        for (term in terms.drop(1)) if (term.first < best.first) best = term
        return Score(best.first, if (best.first == Rating.Excellent) LimitingFactor.NONE else best.second)
    }

    /** Swift's `Int(x.rounded())`. */
    private fun round(x: Double): Int = roundAwayFromZero(x).toInt()
}
