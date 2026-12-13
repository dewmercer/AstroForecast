// android/core/src/test/kotlin/org/davemercer/astroforecast/core/NightCalendarTest.kt
//
// Purpose:
//   Tests for night windows: twilight, polar night and day, and time zone changes.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import org.davemercer.astroforecast.core.TestTime.local
import org.davemercer.astroforecast.core.astronomy.Darkness
import org.davemercer.astroforecast.core.astronomy.NightCalendar
import org.davemercer.astroforecast.core.astronomy.NightWindow
import org.davemercer.astroforecast.core.astronomy.Solar
import org.davemercer.astroforecast.core.models.Coordinate
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.time.LocalDate
import java.time.ZoneId
import java.util.TimeZone

// Ported from NightCalendarTests.cs (NightCalendarTests.swift).
/** Tests for night windows: twilight, polar night and day, and time zone changes. */
class NightCalendarTest {
    /** London. */
    private val london = Coordinate.create(51.51, -0.13)!!
    /** Tromsø, above the Arctic Circle. */
    private val tromso = Coordinate.create(69.65, 18.96)!!
    /** New York. */
    private val newYork = Coordinate.create(40.71, -74.01)!!
    /** Paris. */
    private val paris = Coordinate.create(48.86, 2.35)!!

    /**
     * The night windows from a time.
     *
     * @param now The current time, Unix seconds.
     * @param count How many nights.
     * @param zone The zone's id, e.g. "Europe/London".
     * @param c The place.
     * @return The windows.
     */
    private fun nights(now: Double, count: Int, zone: String, c: Coordinate): List<NightWindow> =
        NightCalendar.nights(now, count, ZoneId.of(zone), c)

    /** Test: London Midsummer Has No Astronomical Night. */
    @Test
    fun londonMidsummerHasNoAstronomicalNight() {
        val n = nights(local(2026, 6, 21, 15, zone = "Europe/London"), 1, "Europe/London", london)
        assertEquals(1, n.size)
        assertEquals(Darkness.Nautical, n[0].darkness)
        assertNotNull(n[0].darkInterval)
    }

    /** Test: Tromso Midnight Sun. */
    @Test
    fun tromsoMidnightSun() {
        val night = nights(local(2026, 6, 21, 15, zone = "Europe/Oslo"), 1, "Europe/Oslo", tromso)[0]
        assertEquals(Darkness.None, night.darkness)
        assertTrue(night.darkHours.isEmpty())
        assertNull(night.darkInterval)
    }

    /** Test: Tromso Polar Night. */
    @Test
    fun tromsoPolarNight() {
        val night = nights(local(2026, 12, 21, 15, zone = "Europe/Oslo"), 1, "Europe/Oslo", tromso)[0]
        assertEquals(Darkness.Astronomical, night.darkness)
        assertEquals(24, night.darkHours.size)
    }

    /** Test: Dst Fall Back New York. */
    @Test
    fun dstFallBackNewYork() {
        val n = nights(local(2026, 10, 31, 15, zone = "America/New_York"), 2, "America/New_York", newYork)
        assertEquals(2, n.size)
        assertEquals(25.0 * 3600, n[0].end - n[0].start)
        assertEquals(LocalDate.of(2026, 11, 1), n[1].eveningDate)
        assertEquals(24.0 * 3600, n[1].end - n[1].start)
        assertEquals(local(2026, 11, 1, 12, zone = "America/New_York"), n[1].start)
        val hours = n[0].darkHours
        assertTrue(hours.isNotEmpty())
        for (i in 1 until hours.size) assertEquals(3600.0, hours[i] - hours[i - 1])
    }

    /** Review Focus 1: London's clocks go back at 02:00 on Sunday 25 October 2026, inside the night of the 24th. */
    @Test
    fun nightAcrossOctoberDstChange() {
        val n = nights(local(2026, 10, 24, 12), 2, "Europe/London", london)
        assertEquals(LocalDate.of(2026, 10, 24), n[0].eveningDate)
        assertEquals(25.0 * 3600, n[0].end - n[0].start)
        assertEquals(LocalDate.of(2026, 10, 25), n[1].eveningDate)
        assertEquals(24.0 * 3600, n[1].end - n[1].start)
        assertEquals(local(2026, 10, 25, 12, zone = "Europe/London"), n[1].start)
    }

    /** Test: Dst Spring Paris. */
    @Test
    fun dstSpringParis() {
        val night = nights(local(2026, 3, 28, 15, zone = "Europe/Paris"), 1, "Europe/Paris", paris)[0]
        assertEquals(23.0 * 3600, night.end - night.start)
        assertEquals(28, night.eveningDate.dayOfMonth)
    }

    /** Test: After Midnight Belongs To Previous Evening. */
    @Test
    fun afterMidnightBelongsToPreviousEvening() {
        val night = nights(local(2026, 12, 10, 2, zone = "Europe/London"), 1, "Europe/London", london)[0]
        assertEquals(LocalDate.of(2026, 12, 9), night.eveningDate)
        assertEquals(local(2026, 12, 9, 12, zone = "Europe/London"), night.start)
    }

    /** Test: Seven Nights. */
    @Test
    fun sevenNights() {
        val n = nights(local(2026, 12, 10, 15, zone = "Europe/London"), 7, "Europe/London", london)
        assertEquals(7, n.size)
        for (i in 1 until n.size) assertEquals(n[i - 1].end, n[i].start)
    }

    /** Test: Dark Interval Brackets The Astronomical Threshold. */
    @Test
    fun darkIntervalBracketsTheAstronomicalThreshold() {
        val night = nights(local(2026, 12, 10, 15, zone = "Europe/London"), 1, "Europe/London", london)[0]
        assertEquals(Darkness.Astronomical, night.darkness)
        val interval = night.darkInterval!!
        assertTrue(interval.start > night.start && interval.end < night.end)
        assertTrue(Solar.altitude(interval.start + 120, london) < -18)
        assertTrue(Solar.altitude(interval.start - 120, london) > -18)
        assertTrue(Solar.altitude(interval.end - 120, london) < -18)
        assertTrue(Solar.altitude(interval.end + 120, london) > -18)
    }

    /** Review Focus 1: the place's zone decides the nights, never the phone's zone. */
    @Test
    fun matchesSwiftForAucklandFromALondonPhone() {
        val saved = TimeZone.getDefault()
        TimeZone.setDefault(TimeZone.getTimeZone("Europe/London"))
        try {
            val expected = ParityFixture.load("auckland")
            val c = Coordinate.create(-36.85, 174.76)!!
            val n = NightCalendar.nights(expected.now, 7, ZoneId.of("Pacific/Auckland"), c)
            expected.nights.forEachIndexed { i, swift ->
                assertEquals(swift.eveningDate, n[i].eveningDate.toString())
                assertEquals(swift.start, n[i].start)
                assertEquals(swift.darkHours, n[i].darkHours)
            }
        } finally {
            TimeZone.setDefault(saved)
        }
    }
}
