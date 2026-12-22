// android/core/src/test/kotlin/org/davemercer/astroforecast/core/ForecastTest.kt
//
// Purpose:
//   Tests for the best window, the forecast builder, tonight's summary and the evening alert decision.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import kotlinx.serialization.json.Json
import org.davemercer.astroforecast.core.TestTime.local
import org.davemercer.astroforecast.core.astronomy.Darkness
import org.davemercer.astroforecast.core.astronomy.MoonNight
import org.davemercer.astroforecast.core.astronomy.MoonRiseSet
import org.davemercer.astroforecast.core.astronomy.NightWindow
import org.davemercer.astroforecast.core.astronomy.UnixTime
import org.davemercer.astroforecast.core.forecast.BestWindow
import org.davemercer.astroforecast.core.forecast.Confidence
import org.davemercer.astroforecast.core.forecast.ForecastBuilder
import org.davemercer.astroforecast.core.forecast.HourForecast
import org.davemercer.astroforecast.core.forecast.NightForecast
import org.davemercer.astroforecast.core.forecast.NightScore
import org.davemercer.astroforecast.core.forecast.TonightSummary
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Interval
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.notifications.NotificationDecider
import org.davemercer.astroforecast.core.notifications.NotificationDecision
import org.davemercer.astroforecast.core.notifications.NotificationRule
import org.davemercer.astroforecast.core.notifications.ScoreKind
import org.davemercer.astroforecast.core.openmeteo.AirQualityDecoder
import org.davemercer.astroforecast.core.openmeteo.ForecastBundle
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoDecoder
import org.davemercer.astroforecast.core.openmeteo.WeatherForecast
import org.davemercer.astroforecast.core.seeing.FactorKind
import org.davemercer.astroforecast.core.seeing.LimitingFactor as L
import org.davemercer.astroforecast.core.seeing.Score
import org.davemercer.astroforecast.core.seeing.Scoring
import org.davemercer.astroforecast.core.seeing.ScoringOptions
import org.davemercer.astroforecast.core.seeing.SeeingEstimate
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID

/** Builders for hours and nights shared by the forecast tests. */
object Builders {
    /** An arbitrary base instant, Unix seconds. */
    const val T0 = 1_800_000_000.0
    /** Good seeing, 1–2″. */
    private val goodSeeing = SeeingEstimate(Rating.Good, 1.0, 2.0, null, null)

    /**
     * A plain hour whose planetary and deep-sky scores are the same.
     *
     * @param time The hour's start, Unix seconds.
     * @param rating Its rating; Good by default.
     * @param factor What limits it; none by default.
     * @return The hour.
     */
    fun hour(time: Double, rating: Rating = Rating.Good, factor: L? = null): HourForecast {
        val score = Score(rating, factor ?: L.NONE)
        return HourForecast(time, Hours.plain(time), goodSeeing, Rating.Good, false, -30.0, -10.0, 0.0, score, score)
    }

    /**
     * A night lasting a day from `start`, with one hour 10 h in (or none) and the scores given (Good otherwise).
     *
     * @param start The night's start, Unix seconds.
     * @param evening Its evening date.
     * @param zone The IANA time zone id.
     * @param withHours Whether it has its hour; true by default.
     * @param planetary The planetary score, or null for Good.
     * @param deepSky The deep-sky score, or null for Good.
     * @return The night.
     */
    fun night(
        start: Double,
        evening: LocalDate,
        zone: String = "UTC",
        withHours: Boolean = true,
        planetary: NightScore? = null,
        deepSky: NightScore? = null,
    ): NightForecast {
        val window = NightWindow(evening, start, start + 86_400, ZoneId.of(zone), Darkness.Astronomical, null, emptyList())
        val score = NightScore(Rating.Good, null, L.NONE)
        return NightForecast(
            window, if (withHours) listOf(hour(start + 36_000)) else emptyList(), planetary ?: score, deepSky ?: score,
            Confidence.Normal, Confidence.Normal, 0.0, MoonNight(false, emptyList(), null),
        )
    }
}

// Ported from ScoringTests.cs (BestWindowTests.swift).
/** Tests for the best window: the longest run of the best-rated hours. */
class BestWindowTest {
    /** An arbitrary base instant, Unix seconds. */
    private val t0 = Builders.T0
    /**
     * Hourly ratings from [t0], one an hour.
     *
     * @param values The ratings, 1–5.
     * @return The (time, rating) pairs.
     */
    private fun of(vararg values: Int) = values.mapIndexed { i, v -> (t0 + i * 3600.0) to Rating.of(v) }
    /**
     * An interval as hour offsets from [t0].
     *
     * @param i The interval.
     * @return The start and end offsets, hours.
     */
    private fun span(i: Interval) = listOf(((i.start - t0) / 3600).toInt(), ((i.end - t0) / 3600).toInt())

    /** Test: Prefers Two Hour Run Over Single Peak. */
    @Test
    fun prefersTwoHourRunOverSinglePeak() {
        val r = BestWindow.find(of(3, 5, 3, 4, 4, 4, 2))!!
        assertEquals(Rating.Good, r.first)
        assertEquals(listOf(3, 6), span(r.second))
    }

    /** Test: Longest Run Wins. */
    @Test fun longestRunWins() = assertEquals(listOf(3, 6), span(BestWindow.find(of(4, 4, 2, 4, 4, 4))!!.second))
    /** Test: Earliest On Tie. */
    @Test fun earliestOnTie() = assertEquals(listOf(0, 2), span(BestWindow.find(of(4, 4, 2, 4, 4))!!.second))

    /** Test: Single Hour Fallback. */
    @Test
    fun singleHourFallback() {
        val r = BestWindow.find(of(2, 4, 2))!!
        assertEquals(Rating.Good, r.first)
        assertEquals(listOf(1, 2), span(r.second))
    }

    /** Test: Gaps Break Runs. */
    @Test
    fun gapsBreakRuns() = assertEquals(listOf(0, 1), span(BestWindow.find(listOf(t0 to Rating.Good, (t0 + 7200) to Rating.Good))!!.second))

    /** Test: Empty Is Null. */
    @Test fun emptyIsNull() = assertNull(BestWindow.find(emptyList()))
}

// Ported from ForecastTests.cs (ForecastBuilderTests.swift, including IgnoreMoonTests).
/** Tests for building nights from a forecast. */
class ForecastBuilderTest {
    /** London. */
    private val london = Coordinate.create(51.51, -0.13)!!
    /** Tromsø, above the Arctic Circle. */
    private val tromso = Coordinate.create(69.65, 18.96)!!

    /**
     * The London forecast fixture and an afternoon 15 hours after its first hour.
     *
     * @return The bundle and the afternoon.
     */
    private fun londonBundle(): Pair<ForecastBundle, Double> {
        val weather = OpenMeteoDecoder.forecast(Fixtures.read("forecast-london"))
        val aerosol = AirQualityDecoder.aerosolOpticalDepth(Fixtures.read("air-quality-london"))
        val first = weather.hours[0].time
        return ForecastBundle(weather, aerosol, first) to first + 15 * 3600
    }

    /**
     * Builds the London fixture's nights.
     *
     * @param now The current time, or null for the fixture's afternoon.
     * @param options The scoring options; the defaults by default.
     * @return The nights.
     */
    private fun buildLondon(now: Double? = null, options: ScoringOptions = ScoringOptions()): List<NightForecast> {
        val (bundle, afternoon) = londonBundle()
        return ForecastBuilder.build(bundle, london, now ?: afternoon, options = options)
    }

    /**
     * The local date of a moment in a zone.
     *
     * @param time The moment, Unix seconds.
     * @param zone The IANA time zone id.
     * @return The local date.
     */
    private fun localDay(time: Double, zone: String) = UnixTime.zoned(time, ZoneId.of(zone)).toLocalDate()

    /** Test: Builds Seven Nights Of Dark Hours Only. */
    @Test
    fun buildsSevenNightsOfDarkHoursOnly() {
        val nights = buildLondon()
        assertEquals(7, nights.size)
        assertTrue(nights.any { it.hours.isNotEmpty() })
        for (night in nights) for (hour in night.hours) {
            assertTrue(hour.sunAltitude < 0)
            assertTrue(hour.time in night.window.darkHours)
        }
    }

    /** Test: Planetary Window Stops Before Bright Twilight. */
    @Test
    fun planetaryWindowStopsBeforeBrightTwilight() {
        var checked = 0
        for (night in buildLondon()) {
            val window = night.planetary.window ?: continue
            if (night.planetary.rating <= Rating.Bad) continue
            checked++
            for (hour in night.hours.filter { it.time >= window.start && it.time < window.end }) assertTrue(hour.sunAltitude < -3)
        }
        assertTrue(checked > 0)
    }

    /** Test: Each Night Has Its Moon Rise And Set. */
    @Test
    fun eachNightHasItsMoonRiseAndSet() {
        val nights = buildLondon()
        for (night in nights) assertEquals(MoonRiseSet.riseAndSet(Interval(night.window.start, night.window.end), london), night.moon)
        assertTrue(nights.any { it.moon.events.isNotEmpty() })
    }

    /** Test: Confidence Bands. */
    @Test
    fun confidenceBands() {
        val nights = buildLondon()
        val n = Confidence.Normal
        val l = Confidence.Low
        assertEquals(listOf(n, n, n, l, l, l, l), nights.map { it.confidence })
        assertEquals(listOf(n, n, l, l, l, l, l), nights.map { it.seeingConfidence })
    }

    /** Test: Limiting Factor Ignores Hour At Window End. */
    @Test
    fun limitingFactorIgnoresHourAtWindowEnd() {
        val t0 = Builders.T0
        val hours = listOf(
            Builders.hour(t0, Rating.Good, L.SEEING),
            Builders.hour(t0 + 3600, Rating.Good, L.TRANSPARENCY),
            Builders.hour(t0 + 7200, Rating.Poor, L.TRANSPARENCY),
        )
        val score = ForecastBuilder.nightScoreOf(hours) { it.planetary }
        assertEquals(Interval(t0, t0 + 7200), score.window)
        assertEquals(L.SEEING, score.limitingFactor)
    }

    /**
     * Two cloudless, calm London days with no AOD, from noon on 23 December 2026.
     *
     * @return The bundle and the moment.
     */
    private fun clearBundle(): Pair<ForecastBundle, Double> {
        val start = local(2026, 12, 23, 12, zone = "Europe/London")
        val hours = (0 until 48).map { Hours.plain(start + it * 3600.0, temperature = 5.0, dewPoint = -5.0, visibility = 30000.0) }
        return ForecastBundle(WeatherForecast(ZoneId.of("Europe/London"), hours), emptyMap(), start) to start + 3 * 3600
    }

    /** Test: Model Disagreement Lowers Confidence. */
    @Test
    fun modelDisagreementLowersConfidence() {
        val (plain, now) = clearBundle()
        val first = ForecastBuilder.build(plain, london, now)[0]
        assertTrue(first.confidence == Confidence.Normal && first.seeingConfidence == Confidence.Normal && first.cloudSpread == null)
        /**
         * The clear bundle with the same model spread in every hour.
         *
         * @param value The spread, percentage points of cloud (0 to 100).
         * @return The bundle.
         */
        fun withSpread(value: Double) = plain.copy(cloudSpread = plain.weather.hours.associate { it.time to value })
        val split = ForecastBuilder.build(withSpread(55.0), london, now)[0]
        assertTrue(split.confidence == Confidence.Low && split.seeingConfidence == Confidence.Low)
        assertTrue(split.cloudSpread == 55.0 && split.modelsDisagree)
        val close = ForecastBuilder.build(withSpread(15.0), london, now)[0]
        assertTrue(close.confidence == Confidence.Normal && close.cloudSpread == 15.0 && !close.modelsDisagree)
    }

    /** Test: Smoke Limits The Night. */
    @Test
    fun smokeLimitsTheNight() {
        val (clear, now) = clearBundle()
        val aerosol = clear.weather.hours.mapIndexed { i, h -> h.time to listOf(1.5, 1.6, 1.7)[i % 3] }.toMap()
        val smoky = clear.copy(aerosol = aerosol)
        for (options in listOf(ScoringOptions(), ScoringOptions(ignoreMoon = true))) {
            val night = ForecastBuilder.build(smoky, london, now, options = options)[0]
            assertTrue(night.hours.size > 3)
            for (hour in night.hours) {
                assertEquals(aerosol[hour.time], hour.aerosolOpticalDepth)
                assertEquals(Rating.Bad, hour.deepSky.rating)
                assertTrue(hour.planetary.rating <= Rating.Poor)
            }
            assertEquals(Rating.Bad, night.deepSky.rating)
            assertEquals(L.haze(1.7), night.deepSky.limitingFactor)
        }
    }

    /** Test: Missing Aod Leaves Scores Unchanged. */
    @Test
    fun missingAodLeavesScoresUnchanged() {
        val (clear, now) = clearBundle()
        val night = ForecastBuilder.build(clear, london, now)[0]
        assertTrue(night.hours.isNotEmpty())
        for (hour in night.hours) {
            assertNull(hour.aerosolOpticalDepth)
            val darkness = Scoring.darkness(hour.sunAltitude, hour.moonAltitude, hour.moonIllumination)
            assertEquals(Scoring.deepSky(hour.weather.cloudCover, hour.transparency, darkness), hour.deepSky)
            assertEquals(Scoring.planetary(hour.weather.cloudCover, hour.sunAltitude, hour.seeing, hour.transparency), hour.planetary)
            assertNotEquals(FactorKind.Haze, hour.deepSky.limitingFactor.kind)
            assertNotEquals(FactorKind.Haze, hour.planetary.limitingFactor.kind)
        }
    }

    /**
     * The night's limiting factor when its hours are limited by these factors.
     *
     * @param factors The limiting factor of each hour.
     * @return The night's limiting factor.
     */
    private fun reason(vararg factors: L): L =
        ForecastBuilder.nightScoreOf(factors.mapIndexed { i, f -> Builders.hour(Builders.T0 + i * 3600.0, Rating.Poor, f) }) { it.deepSky }.limitingFactor

    /** Test: A Bad night whose clearest hour is held back by something other than cloud names that factor. */
    @Test
    fun limitingFactorComesFromTheClearestHours() {
        /**
         * A Bad hour with this cloud and limiting factor.
         *
         * @param offset Hours after the first hour.
         * @param cloud Total cloud, percent (0 to 100).
         * @param factor What limits its scores.
         * @return The hour.
         */
        fun hour(offset: Int, cloud: Double, factor: L): HourForecast {
            val h = Builders.hour(Builders.T0 + offset * 3600.0, Rating.Bad, factor)
            return h.copy(weather = h.weather.copy(cloudCover = cloud))
        }
        val hours = listOf(hour(0, 100.0, L.cloud(100)), hour(1, 0.0, L.jetStream(40)), hour(2, 100.0, L.cloud(100)))
        val score = ForecastBuilder.nightScoreOf(hours) { it.planetary }
        assertEquals(Rating.Bad, score.rating)
        assertEquals(L.jetStream(40), score.limitingFactor)
    }

    /** Test: Night Reason Counts AFactor Across Values And Shows The Most Severe. */
    @Test
    fun nightReasonCountsAFactorAcrossValuesAndShowsTheMostSevere() {
        assertEquals(FactorKind.Haze, reason(L.moon(50), L.haze(0.6), L.haze(0.7), L.moon(50), L.haze(0.8)).kind)
        assertEquals(L.cloud(62), reason(L.cloud(25), L.cloud(62), L.cloud(51)))
        assertEquals(L.haze(0.9), reason(L.haze(0.6), L.haze(0.9), L.haze(0.7)))
        assertEquals(L.jetStream(55), reason(L.jetStream(40), L.jetStream(55)))
        assertEquals(L.gusts(14), reason(L.gusts(9), L.gusts(14), L.gusts(11)))
        assertEquals(L.moon(72), reason(L.moon(70), L.moon(72)))
        val t0 = Builders.T0
        val hours = listOf(
            Builders.hour(t0, Rating.Poor, L.cloud(30)),
            Builders.hour(t0 + 3600, Rating.Poor, L.cloud(55)),
            Builders.hour(t0 + 7200, Rating.Bad, L.cloud(95)),
        )
        assertEquals(L.cloud(55), ForecastBuilder.nightScoreOf(hours) { it.deepSky }.limitingFactor)
    }

    /** Test: Night Rating Equals Best Window Rating. */
    @Test
    fun nightRatingEqualsBestWindowRating() {
        for (night in buildLondon()) {
            val planetary = BestWindow.find(night.hours.map { it.time to it.planetary.rating })
            val deep = BestWindow.find(night.hours.map { it.time to it.deepSky.rating })
            assertEquals(planetary?.first ?: Rating.Bad, night.planetary.rating)
            assertEquals(planetary?.second, night.planetary.window)
            assertEquals(deep?.first ?: Rating.Bad, night.deepSky.rating)
        }
    }

    /** Test: Past Hours Are Dropped. */
    @Test
    fun pastHoursAreDropped() {
        val (_, now) = londonBundle()
        assertTrue(buildLondon().flatMap { it.hours }.all { it.time >= now - 3600 })
    }

    /** Test: First Night Follows The Time Of Day. */
    @Test
    fun firstNightFollowsTheTimeOfDay() {
        val (_, afternoon) = londonBundle()
        val morning = afternoon - 6 * 3600
        var nights = buildLondon(morning)
        assertEquals(7, nights.size)
        assertEquals(localDay(morning, "Europe/London"), nights[0].window.eveningDate)
        assertEquals(Confidence.Low, nights[3].confidence)

        val beforeDawn = afternoon - 13 * 3600
        nights = buildLondon(beforeDawn)
        assertEquals(7, nights.size)
        assertEquals(localDay(beforeDawn - 86_400, "Europe/London"), nights[0].window.eveningDate)
        assertTrue(nights[0].hours.isNotEmpty())

        assertEquals(localDay(afternoon, "Europe/London"), buildLondon()[0].window.eveningDate)
    }

    /** Test: Midnight Sun Afternoon Keeps Tonight And Is Bad For Deep Sky. */
    @Test
    fun midnightSunAfternoonKeepsTonightAndIsBadForDeepSky() {
        val start = local(2026, 6, 20, 0, zone = "Europe/Oslo")
        val empty = ForecastBundle(WeatherForecast(ZoneId.of("Europe/Oslo"), emptyList()), emptyMap(), start)
        val nights = ForecastBuilder.build(empty, tromso, start + 15 * 3600)
        assertEquals(7, nights.size)
        assertEquals(localDay(start + 15 * 3600, "Europe/Oslo"), nights[0].window.eveningDate)

        val hours = (0 until 96).map { Hours.plain(start + it * 3600.0, temperature = 12.0, dewPoint = 2.0, wind = 2.0, gusts = 3.0, visibility = 30000.0) }
        val bundle = empty.copy(weather = WeatherForecast(ZoneId.of("Europe/Oslo"), hours))
        val night = ForecastBuilder.build(bundle, tromso, start + 13 * 3600)[0]
        assertEquals(Darkness.None, night.window.darkness)
        assertEquals(NightScore(Rating.Bad, null, L.TWILIGHT), night.deepSky)
    }

    /** Test: Moon Limits Deep Sky Unless Ignored. */
    @Test
    fun moonLimitsDeepSkyUnlessIgnored() {
        val (bundle, now) = clearBundle()
        val withMoon = ForecastBuilder.build(bundle, london, now)[0]
        val ignoring = ForecastBuilder.build(bundle, london, now, options = ScoringOptions(ignoreMoon = true))[0]
        assertEquals(withMoon.hours.map { it.time }, ignoring.hours.map { it.time })
        val index = withMoon.hours.indexOfFirst { it.sunAltitude < -18 && it.moonAltitude > 20 }
        assertTrue(index >= 0)
        val moonlit = withMoon.hours[index]
        val dark = ignoring.hours[index]
        assertEquals(FactorKind.Moon, moonlit.deepSky.limitingFactor.kind)
        assertEquals(Score(Rating.Excellent, L.NONE), dark.deepSky)
        assertEquals(moonlit.moonAltitude, dark.moonAltitude)
        assertEquals(FactorKind.Moon, withMoon.deepSky.limitingFactor.kind)
        assertFalse(ignoring.hours.any { it.deepSky.limitingFactor.kind == FactorKind.Moon })
        assertTrue(ignoring.deepSky.rating > withMoon.deepSky.rating)
        assertEquals(withMoon.hours.map { it.planetary }, ignoring.hours.map { it.planetary })
        assertEquals(withMoon.planetary, ignoring.planetary)
        assertFalse(ScoringOptions().ignoreMoon)
    }
}

// Ported from ForecastTests.cs (TonightSummaryTests.swift).
/** Tests for tonight's summary: which night is tonight and when it is stale. */
class TonightSummaryTest {
    /** The first night's start (9 December 2026). */
    private val base = Builders.T0
    /**
     * A night `day` days after the first (9 December 2026).
     *
     * @param day Days after the first night.
     * @param withHours Whether it has an hour; true by default.
     * @param zone The IANA time zone id; UTC by default.
     * @return The night.
     */
    private fun n(day: Int, withHours: Boolean = true, zone: String = "UTC") =
        Builders.night(base + day * 86_400.0, LocalDate.of(2026, 12, 9 + day), zone, withHours)

    /** A saved place. */
    private val home = Place(UUID.randomUUID(), "Home", Coordinate.create(51.0, 0.0)!!)

    /**
     * Tonight's summary, with the app's rule for picking tonight.
     *
     * @param nights The nights, earliest first.
     * @param fetchedAt When the forecast was fetched, or null for the first night's start.
     * @param failed Whether the last fetch failed.
     * @param now The current time, or null for the first night's start.
     * @param place The place, or null for [home].
     * @return The summary, or null when no night has dark hours.
     */
    private fun make(nights: List<NightForecast>, fetchedAt: Double? = null, failed: Boolean = false, now: Double? = null, place: Place? = null) =
        TonightSummary.make(place ?: home, nights, fetchedAt ?: base, failed, now ?: base)

    /** Test: Picks Tonight And The Two After. */
    @Test
    fun picksTonightAndTheTwoAfter() {
        val withGap = listOf(n(0, false), n(1), n(2))
        assertEquals(withGap[1], make(withGap)!!.night)
        val five = (0 until 5).map { n(it) }
        val summary = make(five)!!
        assertEquals(five[0], summary.night)
        assertEquals(listOf(five[1], five[2]), summary.nextNights)
        assertNull(make(listOf(n(0, false), n(1, false))))
        assertNull(make(emptyList()))
    }

    /** Test: Stale Only When Fetch Failed And Older Than Six Hours. */
    @Test
    fun staleOnlyWhenFetchFailedAndOlderThanSixHours() {
        val nights = listOf(n(0))
        val now = base + 100_000
        assertTrue(make(nights, now - (6 * 3600 + 1), true, now)!!.isStale)
        assertFalse(make(nights, now - 5 * 3600, true, now)!!.isStale)
        assertFalse(make(nights, now - 10 * 3600, false, now)!!.isStale)
    }

    /** Test: Place Zone Is Kept. */
    @Test
    fun placeZoneIsKept() {
        val sydney = Place(UUID.randomUUID(), "Sydney", Coordinate.create(51.0, 0.0)!!)
        val summary = make(listOf(n(0, zone = "Australia/Sydney")), place = sydney)!!
        assertEquals("Australia/Sydney", summary.timeZone.id)
        assertEquals(sydney.id to "Sydney", summary.placeId to summary.placeName)
    }

    /** Test: Advanced Moves To The Next Dark Night. */
    @Test
    fun advancedMovesToTheNextDarkNight() {
        val nights = (0 until 5).map { n(it) }
        val summary = make(nights, base - 7 * 3600, true)!!
        assertEquals(listOf(nights[1], nights[2]), summary.nextNights)
        val next = summary.advanced()!!
        assertEquals(nights[1], next.night)
        assertEquals(listOf(nights[2], nights[3]), next.nextNights)
        assertTrue(next.fetchedAt == summary.fetchedAt && next.isStale && summary.isStale)
        assertTrue(next.placeId == summary.placeId && next.timeZone.id == summary.timeZone.id)
        val third = next.advanced()!!
        assertEquals(listOf(nights[3], nights[4]), third.nextNights)
        val fourth = third.advanced()!!
        assertEquals(listOf(nights[4]), fourth.nextNights)
        val last = fourth.advanced()!!
        assertEquals(nights[4], last.night)
        assertTrue(last.nextNights.isEmpty())
        assertNull(last.advanced())
    }

    /** Test: Advanced Skips Nights Without Dark Hours. */
    @Test
    fun advancedSkipsNightsWithoutDarkHours() {
        val nights = listOf(n(0), n(1, false), n(2))
        val next = make(nights)!!.advanced()!!
        assertEquals(nights[2], next.night)
        assertTrue(next.nextNights.isEmpty())
        assertNull(make(listOf(n(0), n(1, false)))!!.advanced())
    }

    /** Test: Marked Stale Changes Only The Flag. */
    @Test
    fun markedStaleChangesOnlyTheFlag() {
        val fresh = make(listOf(n(0), n(1)))!!
        val stale = fresh.markedStale()
        assertTrue(stale.isStale && !fresh.isStale)
        assertEquals(fresh.night, stale.night)
        assertEquals(fresh.nextNights, stale.nextNights)
        assertEquals(6.0 * 3600, TonightSummary.STALE_AFTER)
    }
}

// Ported from ForecastTests.cs (NotificationDeciderTests.swift).
/** Tests for the evening alert decision and the best night of the week. */
class NotificationDeciderTest {
    /** The alert's place id. */
    private val placeId = UUID.fromString("11111111-2222-3333-4444-555555555555")
    /** The night's evening, Unix seconds. */
    private val evening = Builders.T0

    /**
     * An interval from the evening, in hours.
     *
     * @param hours Its length, hours.
     * @param startOffset Hours after the evening it starts; 0 by default.
     * @return The interval.
     */
    private fun span(hours: Double, startOffset: Double = 0.0) = Interval(evening + startOffset * 3600, evening + startOffset * 3600 + hours * 3600)

    /**
     * A night with these scores.
     *
     * @param planetary The planetary score.
     * @param deepSky The deep-sky score.
     * @return The night.
     */
    private fun night(planetary: NightScore, deepSky: NightScore) =
        Builders.night(evening, LocalDate.of(2026, 12, 9), planetary = planetary, deepSky = deepSky, withHours = false)

    /**
     * A night score with a window from the evening.
     *
     * @param rating The rating.
     * @param hours The window's length in hours, or null for no window.
     * @param startOffset Hours after the evening the window starts; 0 by default.
     * @return The score.
     */
    private fun s(rating: Rating, hours: Double? = 3.0, startOffset: Double = 0.0) = NightScore(rating, hours?.let { span(it, startOffset) }, L.NONE)

    /**
     * An enabled alert rule.
     *
     * @param kind Which score; either by default.
     * @param threshold The lowest rating worth an alert; Good by default.
     * @return The rule.
     */
    private fun enabled(kind: ScoreKind = ScoreKind.Either, threshold: Rating = Rating.Good) =
        NotificationRule(enabled = true, scoreKind = kind, threshold = threshold)

    /**
     * The alert for tonight, or null: below the threshold, already sent, too short a window, or a window that
     * has already ended.
     *
     * @param n The night.
     * @param rule The alert rule.
     * @param sent Keys of alerts already sent.
     * @return The alert, or null.
     */
    private fun decide(n: NightForecast, rule: NotificationRule, vararg sent: String) = NotificationDecider.decide(n, placeId, rule, sent.toSet())

    /** Test: Default Rule Is Disabled. */
    @Test
    fun defaultRuleIsDisabled() =
        assertEquals(NotificationRule(false, null, ScoreKind.Either, Rating.Good, 16, 0, false), NotificationRule())

    /** Test: Nothing Fires When Disabled Below Threshold Or Short. */
    @Test
    fun nothingFiresWhenDisabledBelowThresholdOrShort() {
        assertNull(decide(night(s(Rating.Excellent), s(Rating.Excellent)), NotificationRule()))
        assertNull(decide(night(s(Rating.Fair), s(Rating.Fair)), enabled()))
        assertNull(decide(night(s(Rating.Excellent, 1.0), s(Rating.Excellent, 1.0)), enabled()))
        assertNull(decide(night(s(Rating.Excellent, null), s(Rating.Excellent, null)), enabled()))
        assertNull(decide(night(s(Rating.Excellent), s(Rating.Poor)), enabled(ScoreKind.DeepSky)))
    }

    /** Test: Two Hour Good Window Fires. */
    @Test
    fun twoHourGoodWindowFires() = assertEquals(
        NotificationDecision(ScoreKind.Planetary, Rating.Good, span(2.0), "11111111-2222-3333-4444-555555555555-2026-12-09", LocalDate.of(2026, 12, 9)),
        decide(night(s(Rating.Good, 2.0), s(Rating.Poor)), enabled()),
    )

    /** Test: Either Picks The Higher Long Enough Candidate. */
    @Test
    fun eitherPicksTheHigherLongEnoughCandidate() {
        val d = decide(night(s(Rating.Good), s(Rating.Excellent)), enabled())!!
        assertEquals(ScoreKind.DeepSky to Rating.Excellent, d.kind to d.rating)
        assertEquals(ScoreKind.Planetary, decide(night(s(Rating.Good), s(Rating.Good)), enabled())!!.kind)
        assertEquals(ScoreKind.Planetary, decide(night(s(Rating.Good), s(Rating.Excellent, 1.0)), enabled())!!.kind)
    }

    /** Test: Already Sent Suppresses. */
    @Test
    fun alreadySentSuppresses() {
        val n = night(s(Rating.Excellent), s(Rating.Excellent))
        assertNull(decide(n, enabled(), "11111111-2222-3333-4444-555555555555-2026-12-09"))
        assertNotNull(decide(n, enabled(), "other"))
    }

    /** Test: Pre Dawn Window Still Fires. */
    @Test
    fun preDawnWindowStillFires() = assertEquals(span(3.0, 7.0), decide(night(s(Rating.Poor), s(Rating.Good, 3.0, 7.0)), enabled())!!.window)

    /**
     * A week of nights with these deep-sky ratings (Bad planetary), each with a 3 h window.
     *
     * @param ratings Each night's deep-sky rating, tonight first.
     * @param confidence The confidence of the fourth night onward; normal by default.
     * @return The nights.
     */
    private fun week(ratings: List<Rating>, confidence: Confidence = Confidence.Normal): List<NightForecast> =
        ratings.mapIndexed { i, rating ->
            val base = night(s(Rating.Bad), NightScore(rating, span(3.0, i * 24.0), L.NONE))
            base.copy(
                window = base.window.copy(eveningDate = LocalDate.of(2026, 12, 9 + i), start = evening + i * 86_400),
                confidence = if (i >= 3) confidence else Confidence.Normal,
            )
        }

    /**
     * A deep-sky rule with the best night of the week on.
     *
     * @param threshold The lowest rating worth an alert; Good by default.
     * @return The rule.
     */
    private fun bestRule(threshold: Rating = Rating.Good) = enabled(ScoreKind.DeepSky, threshold).copy(bestNightOfWeek = true)

    /**
     * The decider's best night of the week.
     *
     * @param nights The nights, tonight first.
     * @param rule The alert rule.
     * @param sent Keys of alerts already sent.
     * @return The best night's alert, or null.
     */
    private fun best(nights: List<NightForecast>, rule: NotificationRule, vararg sent: String) =
        NotificationDecider.bestNight(nights, placeId, rule, sent.toSet())

    /** Test: Best Night Is The Highest Later Night. */
    @Test
    fun bestNightIsTheHighestLaterNight() {
        val best = best(week(listOf(Rating.Fair, Rating.Good, Rating.Excellent, Rating.Good)), bestRule())!!
        assertEquals(Rating.Excellent, best.rating)
        assertEquals(ScoreKind.DeepSky, best.kind)
        assertEquals(LocalDate.of(2026, 12, 11), best.eveningDate)
        assertEquals("best-11111111-2222-3333-4444-555555555555-2026-12-11", best.nightKey)
    }

    /** Test: Best Night Needs The Option And Beats Tonight. */
    @Test
    fun bestNightNeedsTheOptionAndBeatsTonight() {
        assertNull(best(week(listOf(Rating.Fair, Rating.Excellent)), bestRule().copy(bestNightOfWeek = false)))
        assertNull(best(week(listOf(Rating.Fair, Rating.Excellent)), bestRule().copy(enabled = false)))
        assertNull(best(week(listOf(Rating.Excellent, Rating.Good, Rating.Excellent)), bestRule()))
        assertNull(best(week(listOf(Rating.Bad, Rating.Fair, Rating.Fair)), bestRule()))
        assertNull(best(week(listOf(Rating.Fair, Rating.Good, Rating.Excellent)), bestRule(), "best-11111111-2222-3333-4444-555555555555-2026-12-11"))
    }

    /** Test: Best Night Prefers The Earliest Confident Night. */
    @Test
    fun bestNightPrefersTheEarliestConfidentNight() = assertEquals(
        LocalDate.of(2026, 12, 10),
        best(week(listOf(Rating.Fair, Rating.Good, Rating.Good, Rating.Excellent), Confidence.Low), bestRule())!!.eveningDate,
    )

    /** The Apple JSON shape (NotificationRule's CodingKeys); rules saved before bestNightOfWeek read with it off. */
    @Test
    fun ruleUsesAppleJsonAndOldRulesReadWithBestNightOff() {
        val rule = Json.decodeFromString(NotificationRule.serializer(), """{"enabled":true,"scoreKind":"deepSky","threshold":5,"hour":21,"minute":30}""")
        assertEquals(NotificationRule(true, null, ScoreKind.DeepSky, Rating.Excellent, 21, 30, false), rule)
        val id = UUID.fromString("11111111-2222-3333-4444-555555555555")
        val round = NotificationRule(true, id, ScoreKind.Planetary, Rating.Fair, 18, 5, true)
        val text = Json.encodeToString(NotificationRule.serializer(), round)
        assertTrue(""""placeID":"11111111-2222-3333-4444-555555555555"""" in text, text)
        assertTrue(""""threshold":3""" in text, text)
        assertEquals(round, Json.decodeFromString(NotificationRule.serializer(), text))
    }
}
