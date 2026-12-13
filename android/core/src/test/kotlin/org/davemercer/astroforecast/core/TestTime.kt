// android/core/src/test/kotlin/org/davemercer/astroforecast/core/TestTime.kt
//
// Purpose:
//   Test helpers that build Unix-second instants from calendar components.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core

import java.time.LocalDateTime
import java.time.ZoneId

/** Builds Unix-second instants the way the Swift tests build `Date`s from calendar components. */
object TestTime {
    /**
     * A time zone by its IANA id.
     *
     * @param id The IANA id, e.g. "Europe/London".
     * @return The zone.
     */
    fun zone(id: String): ZoneId = ZoneId.of(id)

    /**
     * A local date and time in a zone, as Unix seconds (a skipped time moves forward).
     *
     * @param year The year.
     * @param month The month.
     * @param day The day of the month.
     * @param hour The hour.
     * @param minute The minute; 0 by default.
     * @param zone The IANA time zone id.
     * @return Unix seconds.
     */
    fun local(year: Int, month: Int, day: Int, hour: Int, minute: Int = 0, zone: String = "UTC"): Double =
        LocalDateTime.of(year, month, day, hour, minute).atZone(ZoneId.of(zone)).toEpochSecond().toDouble()

    /**
     * A Julian Day as Unix seconds.
     *
     * @param julianDay The Julian Day.
     * @return Unix seconds.
     */
    fun fromJulianDay(julianDay: Double): Double = (julianDay - 2440587.5) * 86400
}
