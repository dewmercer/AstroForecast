// android/core/src/test/kotlin/org/davemercer/astroforecast/core/ScoringTest.kt
//
// Purpose:
//   Tests for the seeing, transparency and dew models and for scoring.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import org.davemercer.astroforecast.core.Hours.withHumidity
import org.davemercer.astroforecast.core.Hours.withLevel
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.openmeteo.PressureLevel
import org.davemercer.astroforecast.core.openmeteo.WeatherHour
import org.davemercer.astroforecast.core.seeing.AerosolThresholds
import org.davemercer.astroforecast.core.seeing.DewModel
import org.davemercer.astroforecast.core.seeing.LimitingFactor as L
import org.davemercer.astroforecast.core.seeing.Score
import org.davemercer.astroforecast.core.seeing.Scoring
import org.davemercer.astroforecast.core.seeing.SeeingEstimate
import org.davemercer.astroforecast.core.seeing.SeeingModel
import org.davemercer.astroforecast.core.seeing.SeeingTerm
import org.davemercer.astroforecast.core.seeing.TransparencyModel
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import kotlin.math.abs

// Ported from ScoringTests.cs (SeeingModelTests.swift, TransparencyTests.swift, DewTests.swift, ScoringTests.swift).
/** Tests for the seeing model. */
class SeeingModelTest {
    /**
     * An hour's seeing rating.
     *
     * @param h The hour.
     * @return The rating.
     */
    private fun rating(h: WeatherHour) = SeeingModel.estimate(h, null).rating

    /** Test: Calm Stable Is Excellent. */
    @Test fun calmStableIsExcellent() = assertEquals(Rating.Excellent, rating(Hours.fixture(10.0, gusts = 2.0)))

    /** Test: Jet Onset25 Puts Excellent Good Boundary At32 5. */
    @Test
    fun jetOnset25PutsExcellentGoodBoundaryAt32_5() {
        assertEquals(Rating.Excellent, rating(Hours.fixture(32.0)))
        assertEquals(Rating.Good, rating(Hours.fixture(33.0)))
    }

    /** Test: Strong Jet Is Poor Or Worse. */
    @Test fun strongJetIsPoorOrWorse() = assertTrue(rating(Hours.fixture(55.0)) <= Rating.Poor)

    /** Test: Jet Shear And Gusts Are Monotonic. */
    @Test
    fun jetShearAndGustsAreMonotonic() {
        /**
         * Checks that the seeing never improves from one hour to the next.
         *
         * @param hours The hours, from the mildest to the harshest.
         */
        fun monotonic(hours: List<WeatherHour>) {
            var last = Rating.Excellent
            for (h in hours) {
                val r = rating(h)
                assertTrue(r <= last)
                last = r
            }
        }
        monotonic((0 until 13).map { Hours.fixture(10.0 + 5 * it) })
        monotonic((0 until 13).map { Hours.fixture(5.0 + 5 * it, shearProfile = 5.0) })
        monotonic((0 until 21).map { Hours.fixture(10.0, gusts = it.toDouble()) })
    }

    /** Test: Missing Upper Levels Caps At Fair. */
    @Test
    fun missingUpperLevelsCapsAtFair() {
        val e = SeeingModel.estimate(Hours.fixture(10.0, levels = listOf(PressureLevel.HPa1000, PressureLevel.HPa925, PressureLevel.HPa850)), null)
        assertTrue(e.rating <= Rating.Fair)
        assertNull(e.jetStreamSpeed)
    }

    /** Test: Arcseconds Match Rating. */
    @Test
    fun arcsecondsMatchRating() {
        val e = SeeingModel.estimate(Hours.fixture(10.0, gusts = 10.0), null)
        assertEquals(Rating.Good, e.rating)
        assertEquals(1.0 to 1.5, e.arcsecondsMin to e.arcsecondsMax)
    }

    /** Test: Cooling Adds Penalty. */
    @Test
    fun coolingAddsPenalty() {
        val now = Hours.fixture(10.0, gusts = 7.5, temperature = 10.0)
        val prev = Hours.fixture(10.0, gusts = 7.5, temperature = 13.0)
        assertEquals(Rating.Excellent, SeeingModel.estimate(now, null).rating)
        assertEquals(Rating.Good, SeeingModel.estimate(now, prev).rating)
    }

    /** Test: Stable Layer Amplifies Shear. */
    @Test
    fun stableLayerAmplifiesShear() {
        var h = Hours.fixture(10.0)
        val t850 = h.levels.getValue(PressureLevel.HPa850).temperature
        h = h.withLevel(PressureLevel.HPa850) { it.copy(windSpeed = 5.0) }
            .withLevel(PressureLevel.HPa700) { it.copy(windSpeed = 5 + 3 * 1.55, temperature = t850) }
        assertTrue(abs(SeeingModel.estimate(h, null).maxShear!! - 3.75) < 0.01)
    }

    /** Test: Opposing Winds Shear More Than Aligned Winds. */
    @Test
    fun opposingWindsShearMoreThanAlignedWinds() {
        val aligned = Hours.fixture(20.0, shearProfile = 20.0)
        val opposed = aligned.withLevel(PressureLevel.HPa500) { it.copy(windDirection = 90.0) }
        val a = SeeingModel.estimate(aligned, null)
        val o = SeeingModel.estimate(opposed, null)
        assertTrue(a.maxShear!! < 1e-9)
        assertTrue(o.maxShear!! > 8.5)
        assertTrue(o.rating < a.rating)
    }

    /** Test: Largest Penalty Names The Term. */
    @Test
    fun largestPenaltyNamesTheTerm() {
        assertEquals(SeeingTerm.Gusts, SeeingModel.estimate(Hours.fixture(36.0, gusts = 12.0), null).largestPenalty)
        assertEquals(12.0, SeeingModel.estimate(Hours.fixture(36.0, gusts = 12.0), null).windGusts)
        assertEquals(SeeingTerm.JetStream, SeeingModel.estimate(Hours.fixture(60.0), null).largestPenalty)
        val opposed = Hours.fixture(20.0, shearProfile = 20.0).withLevel(PressureLevel.HPa500) { it.copy(windDirection = 90.0) }
        assertEquals(SeeingTerm.Shear, SeeingModel.estimate(opposed, null).largestPenalty)
        assertEquals(
            SeeingTerm.Cooling,
            SeeingModel.estimate(Hours.fixture(10.0, temperature = 10.0), Hours.fixture(10.0, temperature = 13.0)).largestPenalty,
        )
        assertNull(SeeingModel.estimate(Hours.fixture(10.0), null).largestPenalty)
    }
}

/** Tests for the transparency and dew models. */
class TransparencyAndDewTest {
    /**
     * A fixture hour with this humidity, high cloud and visibility.
     *
     * @param rh The relative humidity, %.
     * @param highCloud The high cloud cover, %; 0 by default.
     * @param visibility The visibility in metres, or null.
     * @return The hour.
     */
    private fun hour(rh: Double, highCloud: Double = 0.0, visibility: Double? = null) =
        Hours.fixture(10.0).withHumidity(rh).copy(cloudCoverHigh = highCloud, visibility = visibility)

    /** Test: Dry Clear Is Excellent. */
    @Test fun dryClearIsExcellent() = assertEquals(Rating.Excellent, TransparencyModel.rating(hour(20.0), 0.05))
    /** Test: Humid Hazy Is Poor. */
    @Test fun humidHazyIsPoor() = assertTrue(TransparencyModel.rating(hour(85.0), 0.4) <= Rating.Poor)
    /** Test: Missing Aod Ignored. */
    @Test fun missingAodIgnored() = assertEquals(Rating.Excellent, TransparencyModel.rating(hour(20.0), null))
    /** Test: Low Visibility Costs. */
    @Test
    fun lowVisibilityCosts() {
        assertEquals(Rating.Excellent, TransparencyModel.rating(hour(20.0, highCloud = 20.0), null))
        assertEquals(Rating.Good, TransparencyModel.rating(hour(20.0, highCloud = 20.0, visibility = 5000.0), null))
    }

    /** Test: No Pressure Levels Means No Humidity Penalty. */
    @Test
    fun noPressureLevelsMeansNoHumidityPenalty() =
        assertEquals(Rating.Excellent, TransparencyModel.rating(hour(90.0).copy(levels = emptyMap()), null))

    /**
     * A mild, damp hour (dew point 1.5 °C below the air) with this wind.
     *
     * @param wind The 10 m wind, m/s.
     * @return The hour.
     */
    private fun dewHour(wind: Double) = Hours.fixture(10.0, temperature = 10.0).copy(dewPoint = 8.5, windSpeed10m = wind)

    /** Test: Dew Risk When Spread Small And Calm. */
    @Test fun dewRiskWhenSpreadSmallAndCalm() = assertTrue(DewModel.isRisk(dewHour(1.0)))
    /** Test: No Dew Risk When Windy. */
    @Test fun noDewRiskWhenWindy() = assertFalse(DewModel.isRisk(dewHour(5.0)))
}

/** Tests for scoring: the planetary and deep-sky scores and what limits them. */
class ScoringTest {
    /**
     * A seeing estimate with this rating and terms.
     *
     * @param rating The rating, 1–5.
     * @param jet The jet stream speed, m/s, or null.
     * @param largest The largest seeing term, or null.
     * @param gusts The 10 m gusts, m/s, or null.
     * @return The estimate.
     */
    private fun seeing(rating: Rating, jet: Double? = null, largest: SeeingTerm? = null, gusts: Double? = null) =
        SeeingEstimate(rating, 1.0, 2.0, jet, null, largest, gusts)

    /** A dark night: the Sun at −30°, the Moon down, half lit. */
    private val night = Scoring.darkness(-30.0, -10.0, 0.5)

    /** Test: Heavy Cloud Caps Both. */
    @Test
    fun heavyCloudCapsBoth() {
        assertEquals(Score(Rating.Bad, L.cloud(90)), Scoring.planetary(90.0, -30.0, seeing(Rating.Excellent), Rating.Excellent))
        assertEquals(Score(Rating.Bad, L.cloud(90)), Scoring.deepSky(90.0, Rating.Excellent, night))
    }

    /** Test: Bortle Caps Deep Sky. */
    @Test
    fun bortleCapsDeepSky() {
        assertEquals(
            listOf(Rating.Excellent, Rating.Excellent, Rating.Excellent, Rating.Good, Rating.Fair, Rating.Fair, Rating.Poor, Rating.Poor, Rating.Poor),
            (1..9).map { Scoring.lightPollutionCap(it) },
        )
        assertEquals(Rating.Excellent, Scoring.lightPollutionCap(null))
        assertEquals(Score(Rating.Poor, L.lightPollution(7)), Scoring.deepSky(0.0, Rating.Excellent, night, bortle = 7))
        assertEquals(Rating.Excellent, Scoring.deepSky(0.0, Rating.Excellent, night).rating)
    }

    /** Test: Moon Is Named Before Light Pollution. */
    @Test
    fun moonIsNamedBeforeLightPollution() =
        assertEquals(Score(Rating.Fair, L.moon(50)), Scoring.deepSky(0.0, Rating.Excellent, Scoring.darkness(-30.0, 20.0, 0.5), bortle = 5))

    /** Test: Bright Moon Limits Deep Sky. */
    @Test
    fun brightMoonLimitsDeepSky() =
        assertEquals(Score(Rating.Poor, L.moon(78)), Scoring.deepSky(0.0, Rating.Excellent, Scoring.darkness(-30.0, 20.0, 0.78)))

    /** Test: Ignored Moon Leaves Twilight Only. */
    @Test
    fun ignoredMoonLeavesTwilightOnly() {
        assertEquals(Rating.Excellent to L.NONE, Scoring.darkness(-30.0, 20.0, 0.78, ignoreMoon = true))
        assertEquals(Rating.Fair to L.TWILIGHT, Scoring.darkness(-15.0, 20.0, 1.0, ignoreMoon = true))
    }

    /** Test: Moon Below Horizon Ignored. */
    @Test
    fun moonBelowHorizonIgnored() =
        assertEquals(Score(Rating.Excellent, L.NONE), Scoring.deepSky(0.0, Rating.Excellent, Scoring.darkness(-30.0, -5.0, 1.0)))

    /** Test: Planetary Limited By Jet. */
    @Test
    fun planetaryLimitedByJet() = assertEquals(
        Score(Rating.Poor, L.jetStream(50)),
        Scoring.planetary(0.0, -30.0, seeing(Rating.Poor, 50.0, SeeingTerm.JetStream), Rating.Excellent),
    )

    /** Test: Planetary Names Largest Seeing Penalty. */
    @Test
    fun planetaryNamesLargestSeeingPenalty() {
        /**
         * The planetary limiting factor under fair seeing.
         *
         * @param largest The largest seeing penalty, or null.
         * @return The factor.
         */
        fun factor(largest: SeeingTerm?) =
            Scoring.planetary(0.0, -30.0, seeing(Rating.Fair, 36.0, largest, 12.0), Rating.Excellent).limitingFactor
        assertEquals(L.jetStream(36), factor(SeeingTerm.JetStream))
        assertEquals(L.SEEING, factor(SeeingTerm.Shear))
        assertEquals(L.gusts(12), factor(SeeingTerm.Gusts))
        assertEquals(L.COOLING, factor(SeeingTerm.Cooling))
        assertEquals(L.SEEING, factor(null))
    }

    /** Test: Gusty Night With Moderate Jet Names Gusts. */
    @Test
    fun gustyNightWithModerateJetNamesGusts() = assertEquals(
        Score(Rating.Fair, L.gusts(12)),
        Scoring.planetary(0.0, -30.0, SeeingModel.estimate(Hours.fixture(36.0, gusts = 12.0), null), Rating.Excellent),
    )

    /** Test: Planetary Seeing And Transparency. */
    @Test
    fun planetarySeeingAndTransparency() {
        assertEquals(Score(Rating.Fair, L.SEEING), Scoring.planetary(0.0, -30.0, seeing(Rating.Fair, 20.0), Rating.Excellent))
        assertEquals(Score(Rating.Good, L.TRANSPARENCY), Scoring.planetary(0.0, -30.0, seeing(Rating.Excellent), Rating.Fair))
        assertEquals(L.cloud(60), Scoring.planetary(60.0, -30.0, seeing(Rating.Poor), Rating.Fair).limitingFactor)
        assertEquals(Score(Rating.Excellent, L.NONE), Scoring.planetary(0.0, -30.0, seeing(Rating.Excellent), Rating.Excellent))
    }

    /** Test: Twilight Limits Deep Sky. */
    @Test
    fun twilightLimitsDeepSky() =
        assertEquals(Score(Rating.Poor, L.TWILIGHT), Scoring.deepSky(0.0, Rating.Excellent, Scoring.darkness(-10.0, -5.0, 0.0)))

    /** Test: Planetary Capped In Civil Twilight. */
    @Test
    fun planetaryCappedInCivilTwilight() {
        /**
         * The planetary score under excellent seeing and transparency.
         *
         * @param sun The Sun's altitude, degrees.
         * @param cloud Total cloud, percent (0 to 100); 0 by default.
         * @return The score.
         */
        fun p(sun: Double, cloud: Double = 0.0) = Scoring.planetary(cloud, sun, seeing(Rating.Excellent), Rating.Excellent)
        assertEquals(Score(Rating.Bad, L.TWILIGHT), p(-3.0))
        assertEquals(Score(Rating.Bad, L.TWILIGHT), p(2.0))
        assertEquals(Score(Rating.Poor, L.TWILIGHT), p(-3.1))
        assertEquals(Score(Rating.Poor, L.TWILIGHT), p(-6.0))
        assertEquals(Score(Rating.Excellent, L.NONE), p(-6.1))
        assertEquals(Score(Rating.Poor, L.cloud(60)), p(-4.0, 60.0))
    }

    /** Test: Cloud Cap Thresholds. */
    @Test
    fun cloudCapThresholds() {
        assertEquals(Rating.Excellent, Scoring.cloudCap(24.9))
        assertEquals(Rating.Fair, Scoring.cloudCap(25.0))
        assertEquals(Rating.Poor, Scoring.cloudCap(50.0))
        assertEquals(Rating.Bad, Scoring.cloudCap(80.0))
    }

    /**
     * Both scores for a clear hour with this haze, cloud and darkness.
     *
     * @param aod The aerosol optical depth.
     * @param cloud Total cloud cover, %; 0 by default.
     * @param darkness The darkness rating and its limiting factor, or null for [night].
     * @return The planetary and deep-sky scores.
     */
    private fun scores(aod: Double, cloud: Double = 0.0, darkness: Pair<Rating, L>? = null): Pair<Score, Score> {
        val transparency = TransparencyModel.rating(Hours.fixture(10.0).withHumidity(20.0), aod)
        return Scoring.planetary(cloud, -30.0, seeing(Rating.Excellent), transparency, aod) to
            Scoring.deepSky(cloud, transparency, darkness ?: night, aod)
    }

    /** Test: Smoke And Haze Caps. */
    @Test
    fun smokeAndHazeCaps() {
        assertEquals(Score(Rating.Good, L.TRANSPARENCY), scores(0.3).second)
        assertEquals(Score(Rating.Excellent, L.NONE), scores(0.3).first)
        assertEquals(Score(Rating.Poor, L.haze(0.6)), scores(0.6).second)
        assertEquals(Score(Rating.Excellent, L.NONE), scores(0.6).first)
        assertEquals(Score(Rating.Bad, L.haze(1.5)), scores(1.5).second)
        assertEquals(Score(Rating.Poor, L.haze(1.5)), scores(1.5).first)
        assertEquals(Score(Rating.Poor, L.cloud(60)), scores(0.6, 60.0).second)
        assertEquals(Score(Rating.Bad, L.cloud(90)), scores(1.5, 90.0).second)
        assertEquals(Score(Rating.Poor, L.cloud(60)), scores(1.5, 60.0).first)
        assertEquals(L.haze(1.2), scores(1.234).second.limitingFactor)
        assertEquals(Score(Rating.Bad, L.haze(1.5)), scores(1.5, darkness = Scoring.darkness(-30.0, 20.0, 0.9, ignoreMoon = true)).second)
    }

    /** Test: Aerosol Cap Thresholds Use The Displayed Aod. */
    @Test
    fun aerosolCapThresholdsUseTheDisplayedAod() {
        assertEquals(Rating.Excellent, Scoring.deepSkyAerosolCap(null))
        assertEquals(Rating.Excellent, Scoring.deepSkyAerosolCap(0.44))
        assertEquals(Rating.Poor, Scoring.deepSkyAerosolCap(AerosolThresholds.DEEP_SKY_POOR))
        assertEquals(Rating.Bad, Scoring.deepSkyAerosolCap(AerosolThresholds.DEEP_SKY_BAD))
        assertEquals(Rating.Excellent, Scoring.planetaryAerosolCap(null))
        assertEquals(Rating.Excellent, Scoring.planetaryAerosolCap(0.94))
        assertEquals(Rating.Poor, Scoring.planetaryAerosolCap(AerosolThresholds.PLANETARY_POOR))
        assertEquals(Triple(0.5, 1.0, 1.0), Triple(AerosolThresholds.DEEP_SKY_POOR, AerosolThresholds.DEEP_SKY_BAD, AerosolThresholds.PLANETARY_POOR))
        assertEquals(1.0, AerosolThresholds.displayed(0.96))
        assertEquals(0.4, AerosolThresholds.displayed(0.44))
        assertEquals(0.1, AerosolThresholds.displayed(0.05)) // half away from zero, like Swift's rounded()
        assertEquals(Rating.Bad, Scoring.deepSkyAerosolCap(0.96))
        assertEquals(Rating.Poor, Scoring.planetaryAerosolCap(0.96))
        assertEquals(Rating.Poor, Scoring.deepSkyAerosolCap(0.46))
        assertEquals(Score(Rating.Bad, L.haze(1.0)), scores(0.96).second)
        assertNotEquals(L.haze(0.4), scores(0.44).second.limitingFactor)
    }

    /** Test: Planetary Seeing Wins ATie With Haze. */
    @Test
    fun planetarySeeingWinsATieWithHaze() =
        assertEquals(Score(Rating.Poor, L.SEEING), Scoring.planetary(0.0, -30.0, seeing(Rating.Poor), Rating.Excellent, 1.5))

    /** Test: Missing Aod Changes Nothing. */
    @Test
    fun missingAodChangesNothing() {
        for (cloud in listOf(0.0, 30.0, 60.0, 90.0))
            for (transparency in Rating.entries)
                for ((sun, moon) in listOf(-30.0 to -10.0, -30.0 to 30.0, -10.0 to -10.0, -4.0 to -10.0)) {
                    val dark = Scoring.darkness(sun, moon, 0.8)
                    assertEquals(Scoring.deepSky(cloud, transparency, dark), Scoring.deepSky(cloud, transparency, dark, null))
                    assertEquals(
                        Scoring.planetary(cloud, sun, seeing(Rating.Fair), transparency),
                        Scoring.planetary(cloud, sun, seeing(Rating.Fair), transparency, null),
                    )
                }
    }

    /** Test: Parity Strings Match The Exporter. */
    @Test
    fun parityStringsMatchTheExporter() {
        assertEquals("cloud:80", L.cloud(80).parityString)
        assertEquals("haze:1.0", L.haze(1.0).parityString)
        assertEquals("haze:1.2", L.haze(1.2).parityString)
        assertEquals("jetStream:41", L.jetStream(41).parityString)
        assertEquals("gusts:12", L.gusts(12).parityString)
        assertEquals("moon:78", L.moon(78).parityString)
        assertEquals("lightPollution:7", L.lightPollution(7).parityString)
        assertEquals("none", L.NONE.parityString)
        assertEquals("transparency", L.TRANSPARENCY.parityString)
        assertEquals("twilight", L.TWILIGHT.parityString)
    }
}
