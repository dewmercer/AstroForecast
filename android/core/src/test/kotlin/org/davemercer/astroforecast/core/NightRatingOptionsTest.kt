// android/core/src/test/kotlin/org/davemercer/astroforecast/core/NightRatingOptionsTest.kt
//
// Purpose:
//   Tests for observation windows, the night rating options and consecutive-hour scoring.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import kotlinx.serialization.json.Json
import org.davemercer.astroforecast.core.forecast.BestWindow
import org.davemercer.astroforecast.core.forecast.ForecastBuilder
import org.davemercer.astroforecast.core.forecast.HourForecast
import org.davemercer.astroforecast.core.forecast.NightRatingOptions
import org.davemercer.astroforecast.core.forecast.NightScore
import org.davemercer.astroforecast.core.forecast.ObservationWindow
import org.davemercer.astroforecast.core.models.Interval
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.seeing.LimitingFactor as L
import org.davemercer.astroforecast.core.seeing.Score
import org.davemercer.astroforecast.core.seeing.SeeingEstimate
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.time.ZoneId
import java.time.ZoneOffset

// Ported from NightRatingOptionsTests.swift.

/** Tests for observation windows: clamping, wrapping past midnight and hour membership. */
class ObservationWindowTest {
    /** Test: Covers Hours From Start To Before End. */
    @Test fun coversHoursFromStartToBeforeEnd() {
        val evening = ObservationWindow(19, 24)
        assertEquals(5, evening.length)
        assertEquals(listOf(19, 20, 21, 22, 23), (0 until 24).filter(evening::contains))
    }

    /** Test: Wraps Past Midnight. */
    @Test fun wrapsPastMidnight() {
        val late = ObservationWindow(22, 2)
        assertEquals(4, late.length)
        assertEquals(listOf(0, 1, 22, 23), (0 until 24).filter(late::contains))
    }

    /** Test: Equal Ends Cover The Whole Day. */
    @Test fun equalEndsCoverTheWholeDay() {
        assertEquals(24, ObservationWindow(0, 24).length)
        assertEquals(24, ObservationWindow(18, 18).length)
    }

    /** Test: Clamps Hours. */
    @Test fun clampsHours() = assertEquals(ObservationWindow(0, 24), ObservationWindow(-3, 30))
}

/** Tests for the night rating options: normalizing and splitting hours by window. */
class NightRatingOptionsTest {
    /** Test: Defaults. */
    @Test fun defaults() {
        val options = NightRatingOptions()
        assertTrue(options.windows.isEmpty())
        assertFalse(options.ignoreTwilight)
        assertEquals(1, options.consecutiveHours)
    }

    /** Test: Normalized Keeps Two Windows And Clamps Hours. */
    @Test fun normalizedKeepsTwoWindowsAndClampsHours() {
        val w = ObservationWindow(19, 24)
        val options = NightRatingOptions(listOf(w, w, w), consecutiveHours = 40).normalized()
        assertEquals(2, options.windows.size)
        assertEquals(NightRatingOptions.MAXIMUM_CONSECUTIVE_HOURS, options.consecutiveHours)
        assertEquals(1, NightRatingOptions(consecutiveHours = 0).normalized().consecutiveHours)
    }

    /** Test: Round Trips And Reads Missing Keys. */
    @Test fun roundTripsAndReadsMissingKeys() {
        val json = Json { ignoreUnknownKeys = true }
        val options = NightRatingOptions(listOf(ObservationWindow(19, 24), ObservationWindow(4, 6)), true, 3)
        val text = json.encodeToString(NightRatingOptions.serializer(), options)
        assertEquals(options, json.decodeFromString(NightRatingOptions.serializer(), text))
        assertEquals(NightRatingOptions(), json.decodeFromString(NightRatingOptions.serializer(), "{}"))
        assertTrue(text.contains("\"startHour\":19"))
    }

    /** Test: Windows Use The Places Zone. */
    @Test fun windowsUseThePlacesZone() {
        // 1_800_000_000 is 08:00 UTC, 03:00 in New York.
        val time = 1_800_000_000.0
        val options = NightRatingOptions(listOf(ObservationWindow(2, 4)))
        assertTrue(options.isInWindows(time, ZoneId.of("America/New_York")))
        assertFalse(options.isInWindows(time, ZoneOffset.UTC))
        assertTrue(NightRatingOptions().isInWindows(time, ZoneOffset.UTC))
    }

    /** Test: Splits Hours By Window. */
    @Test fun splitsHoursByWindow() {
        val times = (0 until 12).map { 1_800_000_000.0 + (10 + it) * 3600.0 }
        val options = NightRatingOptions(listOf(ObservationWindow(4, 6), ObservationWindow(22, 1)))
        val hours = options.hoursByWindow(times, { it }, ZoneOffset.UTC).map { w -> w.map { (it / 3600).toInt() % 24 } }
        assertEquals(listOf(listOf(4, 5), listOf(22, 23, 0)), hours)
    }
}

/** Tests for the best average over consecutive hours. */
class BestAverageTest {
    /** An arbitrary base instant, Unix seconds. */
    private val t0 = 1_800_000_000.0

    /**
     * Hourly ratings from [t0], one an hour.
     *
     * @param values The ratings, 1–5.
     * @param gap The index before which an hour is skipped, or null for none.
     * @return The (time, rating) pairs.
     */
    private fun hours(values: List<Int>, gap: Int? = null) =
        values.mapIndexed { i, v -> t0 + (if (gap != null && i >= gap) i + 1 else i) * 3600.0 to Rating.of(v) }

    /**
     * An interval as hour offsets from [t0].
     *
     * @param interval The span.
     * @return The start and end offsets, hours.
     */
    private fun span(interval: Interval) = listOf(((interval.start - t0) / 3600).toInt(), ((interval.end - t0) / 3600).toInt())

    /** Test: Picks The Best Average Run. */
    @Test fun picksTheBestAverageRun() {
        val result = BestWindow.bestAverage(hours(listOf(2, 4, 3, 4, 5, 2)), 3)!!
        assertEquals(Rating.Good, result.first)
        assertEquals(listOf(2, 5), span(result.second))
    }

    /** Test: Average Rounds Half Up. */
    @Test fun averageRoundsHalfUp() = assertEquals(Rating.Good, BestWindow.bestAverage(hours(listOf(3, 4)), 2)!!.first)

    /** Test: Earliest Run Wins ATie. */
    @Test fun earliestRunWinsATie() = assertEquals(listOf(0, 2), span(BestWindow.bestAverage(hours(listOf(4, 4, 1, 4, 4)), 2)!!.second))

    /** Test: Runs Do Not Cross AGap. */
    @Test fun runsDoNotCrossAGap() {
        assertNull(BestWindow.bestAverage(hours(listOf(5, 5, 5, 5), gap = 2), 3))
        assertEquals(listOf(3, 5), span(BestWindow.bestAverage(hours(listOf(2, 2, 5, 5), gap = 2), 2)!!.second))
    }

    /** Test: Too Few Hours Is Null. */
    @Test fun tooFewHoursIsNull() {
        assertNull(BestWindow.bestAverage(hours(listOf(5, 5)), 3))
        assertNull(BestWindow.bestAverage(emptyList(), 1))
    }
}

/** Tests for a night's score under the rating options: windows, twilight and consecutive hours. */
class NightScoreOptionsTest {
    /** 18:00 UTC. */
    private val evening = 1_800_000_000.0 + 10 * 3600
    /** A good seeing estimate, for every hour. */
    private val seeing = SeeingEstimate(Rating.Good, 1.0, 2.0, null, null)

    /**
     * Hours from 18:00 UTC with these deep-sky ratings.
     *
     * @param ratings The deep-sky rating of each hour, 1–5.
     * @param sun The Sun's altitude for each hour index; −30° by default.
     * @return The hours.
     */
    private fun night(ratings: List<Int>, sun: (Int) -> Double = { -30.0 }): List<HourForecast> =
        ratings.mapIndexed { i, value ->
            val rating = Rating.of(value)
            val score = Score(rating, if (rating == Rating.Excellent) L.NONE else L.cloud(60))
            val time = evening + i * 3600.0
            HourForecast(time, Hours.plain(time), seeing, Rating.Good, false, sun(i), -10.0, 0.0, score, score)
        }

    /**
     * A night's deep-sky score under the options.
     *
     * @param hours The hours and their ratings, in time order.
     * @param options How hours and nights are scored.
     * @return The score.
     */
    private fun score(hours: List<HourForecast>, options: NightRatingOptions): NightScore =
        ForecastBuilder.nightScoreOf(hours, options, -18.0, ZoneOffset.UTC) { it.deepSky }

    /**
     * The UTC hour of day a time falls in.
     *
     * @param time The moment, Unix seconds.
     * @return The hour, or null for no time.
     */
    private fun hourOf(time: Double?) = time?.let { (it / 3600).toInt() % 24 }

    /** Test: Defaults Match The Best Window. */
    @Test fun defaultsMatchTheBestWindow() {
        val hours = night(listOf(2, 5, 2, 4, 4, 1))
        val best = BestWindow.find(hours.map { it.time to it.deepSky.rating })!!
        val result = score(hours, NightRatingOptions())
        assertEquals(best.first, result.rating)
        assertEquals(best.second, result.window)
    }

    /** Test: Hours Outside The Windows Are Ignored. */
    @Test fun hoursOutsideTheWindowsAreIgnored() {
        val result = score(night(listOf(5, 5, 1, 1, 1, 1, 1, 4, 4)), NightRatingOptions(listOf(ObservationWindow(20, 22), ObservationWindow(1, 3))))
        assertEquals(Rating.Good, result.rating)
        assertEquals(1, hourOf(result.window?.start))
        assertEquals(3, hourOf(result.window?.end))
    }

    /** Test: Consecutive Hours Score By The Best Average. */
    @Test fun consecutiveHoursScoreByTheBestAverage() {
        val hours = night(listOf(5, 1, 2, 4, 3, 3))
        assertEquals(Rating.Excellent, score(hours, NightRatingOptions()).rating)
        val three = score(hours, NightRatingOptions(consecutiveHours = 3))
        assertEquals(Rating.Fair, three.rating)
        assertEquals(21, hourOf(three.window?.start))
        assertEquals(3 * 3600.0, three.window?.duration)
    }

    /** Test: A Window Shorter Than The Run Is Ignored. */
    @Test fun aWindowShorterThanTheRunIsIgnored() {
        val result = score(night(listOf(5, 5, 1, 1, 3, 3, 3, 3)),
            NightRatingOptions(listOf(ObservationWindow(18, 20), ObservationWindow(22, 2)), consecutiveHours = 3))
        assertEquals(Rating.Fair, result.rating)
        assertEquals(22, hourOf(result.window?.start))
    }

    /** Test: No Run Long Enough Has No Score. */
    @Test fun noRunLongEnoughHasNoScore() = assertEquals(
        NightScore(Rating.Bad, null, L.NO_OBSERVING_WINDOW),
        score(night(listOf(5, 5, 5, 5)), NightRatingOptions(listOf(ObservationWindow(18, 20)), consecutiveHours = 3)),
    )

    /** Test: The Better Window Rates The Night. */
    @Test fun theBetterWindowRatesTheNight() {
        val result = score(night(listOf(3, 3, 1, 1, 1, 1, 4, 4)), NightRatingOptions(listOf(ObservationWindow(18, 20), ObservationWindow(0, 2))))
        assertEquals(Rating.Good, result.rating)
        assertEquals(0, hourOf(result.window?.start))
        assertEquals(2, hourOf(result.window?.end))
    }

    /** Test: Adjoining Windows Are Rated Apart. */
    @Test fun adjoiningWindowsAreRatedApart() {
        val hours = night(listOf(5, 5, 5, 5))
        val windows = listOf(ObservationWindow(18, 20), ObservationWindow(20, 22))
        assertEquals(L.NO_OBSERVING_WINDOW, score(hours, NightRatingOptions(windows, consecutiveHours = 3)).limitingFactor)
        val one = score(hours, NightRatingOptions(windows))
        assertEquals(Rating.Excellent, one.rating)
        assertEquals(18, hourOf(one.window?.start))
        assertEquals(2 * 3600.0, one.window?.duration)
    }

    /** Test: A Tie Goes To The Longer Window. */
    @Test fun aTieGoesToTheLongerWindow() {
        val result = score(night(listOf(4, 4, 1, 4, 4, 4)), NightRatingOptions(listOf(ObservationWindow(18, 20), ObservationWindow(21, 24))))
        assertEquals(21, hourOf(result.window?.start))
        assertEquals(3 * 3600.0, result.window?.duration)
    }

    /** Test: Ignoring Twilight Leaves Twilight Hours Out. */
    @Test fun ignoringTwilightLeavesTwilightHoursOut() {
        val hours = night(listOf(3, 3, 2, 3, 3)) { if (it < 2) -14.0 else -30.0 }
        assertEquals(18, hourOf(score(hours, NightRatingOptions(consecutiveHours = 3)).window?.start))
        val ignored = score(hours, NightRatingOptions(ignoreTwilight = true, consecutiveHours = 3))
        assertEquals(Rating.Fair, ignored.rating)
        assertEquals(20, hourOf(ignored.window?.start))
    }

    /** Test: A Night Of Twilight Only Is Limited By Twilight. */
    @Test fun aNightOfTwilightOnlyIsLimitedByTwilight() = assertEquals(
        NightScore(Rating.Bad, null, L.TWILIGHT),
        score(night(listOf(3, 3, 3)) { -14.0 }, NightRatingOptions(ignoreTwilight = true)),
    )

    /** Test: Planets Use Civil Twilight. */
    @Test fun planetsUseCivilTwilight() = assertEquals(
        Rating.Good,
        ForecastBuilder.nightScoreOf(night(listOf(4, 4, 4)) { -10.0 }, NightRatingOptions(ignoreTwilight = true),
            NightRatingOptions.PLANETARY_TWILIGHT_ALTITUDE, ZoneOffset.UTC) { it.planetary }.rating,
    )
}
