// android/core/src/test/kotlin/org/davemercer/astroforecast/core/AstronomyTest.kt
//
// Purpose:
//   Tests for the Sun and Moon: positions, illumination, rise and set.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import org.davemercer.astroforecast.core.TestTime.fromJulianDay
import org.davemercer.astroforecast.core.TestTime.local
import org.davemercer.astroforecast.core.astronomy.AstroMath
import org.davemercer.astroforecast.core.astronomy.Lunar
import org.davemercer.astroforecast.core.astronomy.MoonEvent
import org.davemercer.astroforecast.core.astronomy.MoonEventKind
import org.davemercer.astroforecast.core.astronomy.MoonNight
import org.davemercer.astroforecast.core.astronomy.MoonRiseSet
import org.davemercer.astroforecast.core.astronomy.Solar
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Interval
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.time.LocalDate
import java.time.ZoneId
import kotlin.math.abs

// Ported from AstronomyTests.cs (SolarTests.swift, LunarTests.swift).
/** Tests for the Sun: Julian days and Meeus's worked examples. */
class SolarTest {
    /** Test: Julian Day Epoch. */
    @Test
    fun julianDayEpoch() = assertEquals(2451545.0, AstroMath.julianDay(local(2000, 1, 1, 12)))

    /** Test: Sun Meeus25a. */
    @Test
    fun sunMeeus25a() {
        val position = Solar.equatorial(2448908.5)
        assertTrue(abs(position.rightAscension - 198.38083) < 0.01)
        assertTrue(abs(position.declination - -7.78507) < 0.01)
    }
}

/** Tests for the Moon: positions, illumination, rise and set, and the dark hours it leaves. */
class LunarTest {
    /** London. */
    private val london = Coordinate.create(51.51, -0.13)!!
    /** Tromsø, above the Arctic Circle. */
    private val tromso = Coordinate.create(69.65, 18.96)!!

    /**
     * The night window starting on a date.
     *
     * @param year The year.
     * @param month The month.
     * @param day The day of the month.
     * @param zone The zone's id, e.g. "Europe/Oslo".
     * @return The night's interval.
     */
    private fun night(year: Int, month: Int, day: Int, zone: String): Interval {
        val date = LocalDate.of(year, month, day)
        val z = ZoneId.of(zone)
        return Interval(
            date.atTime(12, 0).atZone(z).toEpochSecond().toDouble(),
            date.plusDays(1).atTime(12, 0).atZone(z).toEpochSecond().toDouble(),
        )
    }

    /** Test: Moon Meeus47a. */
    @Test
    fun moonMeeus47a() {
        val position = Lunar.equatorial(2448724.5)
        assertTrue(abs(position.rightAscension - 134.688470) < 0.05)
        assertTrue(abs(position.declination - 13.768368) < 0.05)
    }

    /** Test: Moon Illumination Meeus48a. */
    @Test
    fun moonIlluminationMeeus48a() = assertTrue(abs(Lunar.illumination(fromJulianDay(2448724.5)) - 0.6786) < 0.005)

    /** USNO: moonrise 2026-01-04 17:18 UT and moonset 2026-01-05 09:46 UT at 51.51° N, 0.13° W. */
    @Test
    fun londonRiseAndSetMatchUsno() {
        val moon = MoonRiseSet.riseAndSet(night(2026, 1, 4, "Europe/London"), london)
        assertFalse(moon.isUpAtStart)
        assertEquals(listOf(MoonEventKind.Rise, MoonEventKind.Set), moon.events.map { it.kind })
        assertTrue(abs(moon.events[0].time - local(2026, 1, 4, 17, 18)) <= 180)
        assertTrue(abs(moon.events[1].time - local(2026, 1, 5, 9, 46)) <= 180)
        assertTrue(moon.illumination!! in 0.93..0.99)
        assertFalse(moon.isUpAllNight)
        assertFalse(moon.isDownAllNight)
    }

    /** Test: Events Are Within AMinute Of The Crossing. */
    @Test
    fun eventsAreWithinAMinuteOfTheCrossing() {
        val moon = MoonRiseSet.riseAndSet(night(2026, 1, 4, "Europe/London"), london)
        val h = MoonRiseSet.HORIZON_ALTITUDE
        for (e in moon.events) {
            val before = Lunar.altitude(e.time - 60, london)
            val after = Lunar.altitude(e.time + 60, london)
            if (e.kind == MoonEventKind.Rise) assertTrue(before < h && after > h) else assertTrue(before > h && after < h)
        }
    }

    /** Test: Tromso New Moon Is Down All Night. */
    @Test
    fun tromsoNewMoonIsDownAllNight() {
        val moon = MoonRiseSet.riseAndSet(night(2026, 12, 8, "Europe/Oslo"), tromso)
        assertTrue(moon.events.isEmpty())
        assertTrue(moon.isDownAllNight)
        assertNull(moon.illumination)
    }

    /** Test: Tromso Full Moon Is Up All Night. */
    @Test
    fun tromsoFullMoonIsUpAllNight() {
        val moon = MoonRiseSet.riseAndSet(night(2026, 12, 22, "Europe/Oslo"), tromso)
        assertTrue(moon.events.isEmpty())
        assertTrue(moon.isUpAllNight)
        assertTrue(moon.illumination!! > 0.95)
    }

    /** The first night's start. */
    private val base = 1_800_000_000.0
    /**
     * An instant some hours after [base].
     *
     * @param hours The hours after it.
     * @return Unix seconds.
     */
    private fun at(hours: Double) = base + hours * 3600
    /** A Moon that is up, sets at +3 h and rises at +10 h, half lit. */
    private val setThenRise = MoonNight(true, listOf(MoonEvent(MoonEventKind.Set, at(3.0)), MoonEvent(MoonEventKind.Rise, at(10.0))), 0.5)

    /** Test: Is Up Follows The Events. */
    @Test
    fun isUpFollowsTheEvents() {
        assertTrue(setThenRise.isUp(at(1.0)))
        assertFalse(setThenRise.isUp(at(5.0)))
        assertTrue(setThenRise.isUp(at(12.0)))
    }

    /** Test: Is Up During An Interval. */
    @Test
    fun isUpDuringAnInterval() {
        assertTrue(setThenRise.isUpDuring(Interval(at(2.0), at(4.0))))
        assertFalse(setThenRise.isUpDuring(Interval(at(4.0), at(9.0))))
        assertTrue(setThenRise.isUpDuring(Interval(at(4.0), at(11.0))))
    }

    /** Test: Next Event After. */
    @Test
    fun nextEventAfter() {
        assertEquals(MoonEvent(MoonEventKind.Set, at(3.0)), setThenRise.nextEvent(at(0.0)))
        assertEquals(MoonEvent(MoonEventKind.Rise, at(10.0)), setThenRise.nextEvent(at(4.0)))
        assertNull(setThenRise.nextEvent(at(11.0)))
    }
}
