package org.davemercer.astroforecast.core

import java.time.LocalDateTime
import java.time.ZoneId

/** Builds Unix-second instants the way the Swift tests build `Date`s from calendar components. */
object TestTime {
    fun zone(id: String): ZoneId = ZoneId.of(id)

    fun local(year: Int, month: Int, day: Int, hour: Int, minute: Int = 0, zone: String = "UTC"): Double =
        LocalDateTime.of(year, month, day, hour, minute).atZone(ZoneId.of(zone)).toEpochSecond().toDouble()

    fun fromJulianDay(julianDay: Double): Double = (julianDay - 2440587.5) * 86400
}
