// android/core/src/main/kotlin/org/davemercer/astroforecast/core/sky/MeteorShowers.kt
//
// Purpose:
//   The major annual meteor showers and which are active on a date.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.sky

import java.time.LocalDate

// Port of Sky/MeteorShowers.swift via MeteorShowers.cs.

/**
 * The major annual meteor showers (International Meteor Organization calendar). Dates move by a day or so from
 * year to year; the table's are typical.
 *
 * @property start The first active day, as (month, day).
 * @property peak The peak, as (month, day).
 * @property end The last active day, as (month, day).
 * @property zenithalHourlyRate Meteors an hour at the peak under a perfect sky with the radiant overhead.
 * @property radiantDeclination The radiant's declination in degrees, at the peak.
 */
enum class MeteorShower(
    private val start: Pair<Int, Int>,
    private val peak: Pair<Int, Int>,
    private val end: Pair<Int, Int>,
    /** Meteors an hour at the peak under a perfect sky with the radiant overhead. */
    val zenithalHourlyRate: Int,
    /** The radiant's declination in degrees, at the peak. */
    val radiantDeclination: Double,
) {
    /** The Quadrantids, peaking around 3 January. */
    Quadrantids(12 to 28, 1 to 3, 1 to 12, 110, 49.0),
    /** The Lyrids, peaking around 22 April. */
    Lyrids(4 to 14, 4 to 22, 4 to 30, 18, 33.0),
    /** The Eta Aquariids, peaking around 6 May. */
    EtaAquariids(4 to 19, 5 to 6, 5 to 28, 50, -1.0),
    /** The Southern Delta Aquariids, peaking around 30 July. */
    SouthernDeltaAquariids(7 to 12, 7 to 30, 8 to 23, 25, -16.0),
    /** The Perseids, peaking around 12 August. */
    Perseids(7 to 17, 8 to 12, 8 to 24, 100, 58.0),
    /** The Draconids, peaking around 8 October. */
    Draconids(10 to 6, 10 to 8, 10 to 10, 10, 54.0),
    /** The Orionids, peaking around 21 October. */
    Orionids(10 to 2, 10 to 21, 11 to 7, 20, 16.0),
    /** The Leonids, peaking around 17 November. */
    Leonids(11 to 6, 11 to 17, 11 to 30, 15, 21.0),
    /** The Geminids, peaking around 14 December. */
    Geminids(12 to 4, 12 to 14, 12 to 20, 150, 32.0),
    /** The Ursids, peaking around 22 December. */
    Ursids(12 to 17, 12 to 22, 12 to 26, 10, 75.0);

    /** The start as month × 100 + day, for comparing dates. */
    internal val startValue get() = start.first * 100 + start.second
    /** The peak as month × 100 + day. */
    internal val peakValue get() = peak.first * 100 + peak.second
    /** The end as month × 100 + day. */
    internal val endValue get() = end.first * 100 + end.second
    /** The peak, as (month, day). */
    internal val peakMonthDay get() = peak
}

/**
 * A shower active on a night, with the date of its peak.
 *
 * @property shower The shower.
 * @property peak The peak's year, month and day.
 */
data class ActiveShower(val shower: MeteorShower, val peak: LocalDate)

/** Looks up the showers active on a night. */
object MeteorShowers {
    /**
     * The showers active on the night that starts on [evening], with the date of each one's peak.
     *
     * @param evening The night's evening date.
     * @return The active showers, or none when the date is incomplete.
     */
    fun active(evening: LocalDate): List<ActiveShower> {
        val today = evening.monthValue * 100 + evening.dayOfMonth
        val active = mutableListOf<ActiveShower>()
        for (shower in MeteorShower.entries) {
            val first = shower.startValue
            val last = shower.endValue
            val wraps = first > last
            if (if (wraps) !(today >= first || today <= last) else !(today >= first && today <= last)) continue
            val peakYear = if (wraps && shower.peakValue < first && today >= first) evening.year + 1 else evening.year
            val (month, day) = shower.peakMonthDay
            active.add(ActiveShower(shower, LocalDate.of(peakYear, month, day)))
        }
        return active
    }
}
