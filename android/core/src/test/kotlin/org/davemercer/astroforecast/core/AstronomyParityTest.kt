// android/core/src/test/kotlin/org/davemercer/astroforecast/core/AstronomyParityTest.kt
//
// Purpose:
//   Tests that Sun and Moon positions and night windows match the Swift Kit for every parity case.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import org.davemercer.astroforecast.core.astronomy.Lunar
import org.davemercer.astroforecast.core.astronomy.MoonRiseSet
import org.davemercer.astroforecast.core.astronomy.NightCalendar
import org.davemercer.astroforecast.core.astronomy.Solar
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Interval
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.MethodSource
import java.time.ZoneId
import kotlin.math.abs

/** Sun and Moon positions and night windows against the Swift Kit's output for every parity case. */
class AstronomyParityTest {
    companion object {
        /** How close the Kotlin and Swift numbers must be. */
        private const val TOLERANCE = 1e-6

        /**
         * The parity cases exported from the Swift Kit.
         *
         * @return The cases.
         */
        @JvmStatic
        fun cases() = ParityFixture.cases()
    }

    /**
     * Test: Night Windows And Positions Match Swift.
     *
     * @param c The parity case.
     */
    @ParameterizedTest
    @MethodSource("cases")
    fun nightWindowsAndPositionsMatchSwift(c: ParityCase) {
        val expected = ParityFixture.load(c.id)
        val coordinate = Coordinate.create(c.latitude, c.longitude)!!
        for (night in expected.nights) {
            val window = NightCalendar.nights(night.start, 1, ZoneId.of(night.timeZone), coordinate)[0]
            val where = "${c.id} ${night.eveningDate}"
            assertTrue(night.eveningDate == window.eveningDate.toString(), where)
            assertTrue(night.end == window.end, where)
            assertTrue(night.darkness == window.darkness.name.lowercase(), where)
            assertTrue(night.darkHours == window.darkHours, where)
            val di = window.darkInterval
            assertTrue(
                if (night.darkInterval == null) di == null else di != null && night.darkInterval[0] == di.start && night.darkInterval[1] == di.end,
                "$where dark interval",
            )

            val moon = MoonRiseSet.riseAndSet(Interval(night.start, night.end), coordinate)
            assertTrue(night.moon.isUpAtStart == moon.isUpAtStart, where)
            assertTrue(
                night.moon.events.map { it.kind to it.time } == moon.events.map { it.kind.name.lowercase() to it.time },
                "$where moon events",
            )
            assertTrue(close(night.moon.illumination, moon.illumination), "$where moon illumination")
            assertTrue(close(night.moonIlluminationAtMidnight, Lunar.illumination(night.start + 12 * 3600)), where)

            for (hour in night.hours) {
                val at = "$where ${hour.time}"
                assertTrue(close(hour.sunAltitude, Solar.altitude(hour.time, coordinate)), "$at sun")
                assertTrue(close(hour.moonAltitude, Lunar.altitude(hour.time, coordinate)), "$at moon")
                assertTrue(close(hour.moonIllumination, Lunar.illumination(hour.time)), "$at illumination")
            }
        }
    }

    /**
     * Whether two optional values agree within [TOLERANCE] (both null counts as agreeing).
     *
     * @param a The Swift value.
     * @param b The Kotlin value.
     * @return True when they agree.
     */
    private fun close(a: Double?, b: Double?): Boolean =
        if (a == null) b == null else b != null && abs(a - b) <= TOLERANCE
}
