// android/core/src/test/kotlin/org/davemercer/astroforecast/core/SkyTest.kt
//
// Purpose:
//   Tests for What's up: planets, deep-sky objects, meteor showers and lunar eclipses.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import org.davemercer.astroforecast.core.astronomy.AstroMath
import org.davemercer.astroforecast.core.astronomy.Equatorial
import org.davemercer.astroforecast.core.astronomy.NightCalendar
import org.davemercer.astroforecast.core.astronomy.NightWindow
import org.davemercer.astroforecast.core.astronomy.UnixTime
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.sky.DeepSkyCatalog
import org.davemercer.astroforecast.core.sky.EclipseKind
import org.davemercer.astroforecast.core.sky.LunarEclipses
import org.davemercer.astroforecast.core.sky.MeteorShower
import org.davemercer.astroforecast.core.sky.MeteorShowers
import org.davemercer.astroforecast.core.sky.Planet
import org.davemercer.astroforecast.core.sky.Planets
import org.davemercer.astroforecast.core.sky.SkyCache
import org.davemercer.astroforecast.core.sky.SkyTonight
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.cos
import kotlin.math.sin

// Mirrors SkyTests.swift via SkyTests.cs.
/** Tests for What's up: planets, deep-sky objects, meteor showers and lunar eclipses. */
class SkyTest {
    /** London. */
    private val london = Coordinate.create(51.51, -0.13)!!
    /** London's time zone. */
    private val londonZone = ZoneId.of("Europe/London")

    /**
     * A UTC date and time as Unix seconds.
     *
     * @param year The year.
     * @param month The month.
     * @param day The day of the month.
     * @param hour The hour; 0 by default.
     * @param minute The minute; 0 by default.
     * @return Unix seconds.
     */
    private fun utc(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0) =
        LocalDateTime.of(year, month, day, hour, minute).toEpochSecond(ZoneOffset.UTC).toDouble()

    /**
     * The angle between two positions on the sky.
     *
     * @param a One position.
     * @param b The other.
     * @return The angle, degrees.
     */
    private fun separation(a: Equatorial, b: Equatorial): Double {
        /**
         * Degrees to radians.
         *
         * @param d The angle, degrees.
         * @return The angle, radians.
         */
        fun r(d: Double) = d * Math.PI / 180
        val c = sin(r(a.declination)) * sin(r(b.declination)) +
            cos(r(a.declination)) * cos(r(b.declination)) * cos(r(a.rightAscension - b.rightAscension))
        return acos(c.coerceIn(-1.0, 1.0)) * 180 / Math.PI
    }

    /**
     * JPL Horizons, 2026-12-10 00:00 (0) and 2031-06-15 12:00 UT (1): within a tenth of a degree.
     *
     * @param planet The planet.
     * @param whenIndex Which of the two times (0 or 1).
     * @param ra The right ascension from Horizons, degrees (0 to 360).
     * @param dec The declination from Horizons, degrees (-90 to 90).
     */
    @ParameterizedTest
    @CsvSource(
        "Mercury,0,243.71985,-20.76104", "Mercury,1,92.62034,25.05328",
        "Venus,0,212.51284,-10.52977", "Venus,1,131.79619,19.92794",
        "Mars,0,157.81509,12.05720", "Mars,1,211.79890,-14.09756",
        "Jupiter,0,149.51621,13.29683", "Jupiter,1,263.59393,-22.83961",
        "Saturn,0,8.29051,0.80338", "Saturn,1,72.81763,21.01113",
        "Uranus,0,61.08240,20.63176", "Uranus,1,82.46695,23.36631",
        "Neptune,0,2.03587,-0.63538", "Neptune,1,14.70182,4.61633",
    )
    /**
     * JPL Horizons, 2026-12-10 00:00 (0) and 2031-06-15 12:00 UT (1): within a tenth of a degree.
     *
     * @param planet The planet.
     * @param whenIndex 0 for 2026-12-10, 1 for 2031-06-15.
     * @param ra The right ascension expected, hours.
     * @param dec The declination expected, degrees.
     */
    fun planetPositionsMatchJpl(planet: Planet, whenIndex: Int, ra: Double, dec: Double) {
        val time = if (whenIndex == 0) utc(2026, 12, 10) else utc(2031, 6, 15, 12)
        val position = Planets.equatorial(planet, AstroMath.julianDay(time))
        assertTrue(separation(position, Equatorial(ra, dec)) < 0.1, "$planet $whenIndex")
    }

    /** Test: Finds Known Lunar Eclipses. */
    @Test
    fun findsKnownLunarEclipses() {
        val eclipses = LunarEclipses.inRange(utc(2025, 1, 1), utc(2029, 1, 1))
        val expected = listOf(
            EclipseKind.Total to utc(2025, 3, 14, 6, 59), EclipseKind.Total to utc(2025, 9, 7, 18, 12),
            EclipseKind.Total to utc(2026, 3, 3, 11, 34), EclipseKind.Partial to utc(2026, 8, 28, 4, 13),
            EclipseKind.Partial to utc(2028, 1, 12, 4, 13), EclipseKind.Partial to utc(2028, 7, 6, 18, 20),
            EclipseKind.Total to utc(2028, 12, 31, 16, 52),
        )
        assertEquals(expected.size, eclipses.size)
        for ((eclipse, e) in eclipses.zip(expected)) {
            assertEquals(e.first, eclipse.kind)
            assertTrue(abs(eclipse.greatest - e.second) < 3 * 60)
            assertTrue(eclipse.partialStart < eclipse.greatest && eclipse.greatest < eclipse.partialEnd)
            assertEquals(e.first == EclipseKind.Total, eclipse.totality != null)
        }
    }

    /** Test: Meteor Showers Follow The Calendar. */
    @Test
    fun meteorShowersFollowTheCalendar() {
        val december = MeteorShowers.active(LocalDate.of(2026, 12, 10))
        assertEquals(listOf(MeteorShower.Geminids), december.map { it.shower })
        assertEquals(LocalDate.of(2026, 12, 14), december[0].peak)
        assertEquals(150, MeteorShower.Geminids.zenithalHourlyRate)
        assertTrue(MeteorShowers.active(LocalDate.of(2026, 12, 30)).any { it.shower == MeteorShower.Quadrantids && it.peak == LocalDate.of(2027, 1, 3) })
        assertTrue(MeteorShowers.active(LocalDate.of(2027, 1, 2)).any { it.shower == MeteorShower.Quadrantids && it.peak == LocalDate.of(2027, 1, 3) })
        assertTrue(MeteorShowers.active(LocalDate.of(2027, 3, 5)).isEmpty())
    }

    /**
     * The London night starting on a date.
     *
     * @param year The year.
     * @param month The month.
     * @param day The day of the month.
     * @return The night window.
     */
    private fun night(year: Int, month: Int, day: Int): NightWindow {
        val noon = LocalDateTime.of(year, month, day, 12, 0).atZone(londonZone).toEpochSecond().toDouble()
        return NightCalendar.nights(noon, 1, londonZone, london)[0]
    }

    /** The same objects, heights and times as the Kit for this night. */
    @Test
    fun deepSkyObjectsMatchTheKit() {
        val sky = SkyTonight.compute(night(2026, 12, 10), london)
        assertEquals(listOf("M39", "M31", "M33", "M45", "M42", "M37", "M35", "M48", "M44", "M13"), sky.deepSky.map { it.obj.id })
        val andromeda = sky.deepSky[1]
        assertEquals(79.76, andromeda.highestAltitude, 0.005)
        assertEquals(1796930700.0, andromeda.highestAt)
        assertEquals(1796968312.0, sky.deepSky.last().highestAt, 0.5)
        assertEquals(50, DeepSkyCatalog.OBJECTS.size)
    }

    /** Test: Sky Cache Computes Each Night Once. */
    @Test
    fun skyCacheComputesEachNightOnce() {
        var calls = 0
        val cache = SkyCache(2) { w, c -> calls++; SkyTonight.compute(w, c) }
        val paris = Coordinate.create(48.8566, 2.3522)!!
        assertEquals(SkyTonight.compute(night(2026, 12, 10), london).deepSky, cache.sky(night(2026, 12, 10), london).deepSky)
        cache.sky(night(2026, 12, 10), london)
        assertEquals(1, calls)
        cache.sky(night(2026, 12, 10), paris)
        cache.sky(night(2026, 12, 11), london)
        assertEquals(3, calls)
        cache.sky(night(2026, 12, 10), london)
        assertEquals(4, calls)
    }

    /** Test: Planets Up On ADecember Night. */
    @Test
    fun planetsUpOnADecemberNight() {
        val sky = SkyTonight.compute(night(2026, 12, 10), london)
        val names = sky.planets.map { it.planet }
        assertTrue(Planet.Jupiter in names)
        assertTrue(Planet.Saturn in names)
        assertTrue(Planet.Mars in names)
        assertFalse(Planet.Mercury in names)
        val jupiter = sky.planets.first { it.planet == Planet.Jupiter }
        assertTrue(jupiter.highestAltitude in 45.0..55.0)
        assertEquals(listOf(MeteorShower.Geminids), sky.showers.map { it.shower })
        assertNull(sky.lunarEclipse)
        assertEquals(sky.planets.map { it.highestAt }.sorted(), sky.planets.map { it.highestAt })
    }

    /** Test: Lunar Eclipses Seen From The Place Only. */
    @Test
    fun lunarEclipsesSeenFromThePlaceOnly() {
        assertEquals(EclipseKind.Total, SkyTonight.compute(night(2025, 9, 7), london).lunarEclipse?.kind)
        assertNull(SkyTonight.compute(night(2026, 3, 2), london).lunarEclipse)
        assertNull(SkyTonight.compute(night(2026, 3, 3), london).lunarEclipse)
    }
}
