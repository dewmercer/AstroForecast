package org.davemercer.astroforecast.core.sky

import java.time.LocalDate

// Port of Sky/MeteorShowers.swift via MeteorShowers.cs.

enum class MeteorShower(
    private val start: Pair<Int, Int>,
    private val peak: Pair<Int, Int>,
    private val end: Pair<Int, Int>,
    /** Meteors an hour at the peak under a perfect sky with the radiant overhead. */
    val zenithalHourlyRate: Int,
    /** The radiant's declination in degrees, at the peak. */
    val radiantDeclination: Double,
) {
    Quadrantids(12 to 28, 1 to 3, 1 to 12, 110, 49.0),
    Lyrids(4 to 14, 4 to 22, 4 to 30, 18, 33.0),
    EtaAquariids(4 to 19, 5 to 6, 5 to 28, 50, -1.0),
    SouthernDeltaAquariids(7 to 12, 7 to 30, 8 to 23, 25, -16.0),
    Perseids(7 to 17, 8 to 12, 8 to 24, 100, 58.0),
    Draconids(10 to 6, 10 to 8, 10 to 10, 10, 54.0),
    Orionids(10 to 2, 10 to 21, 11 to 7, 20, 16.0),
    Leonids(11 to 6, 11 to 17, 11 to 30, 15, 21.0),
    Geminids(12 to 4, 12 to 14, 12 to 20, 150, 32.0),
    Ursids(12 to 17, 12 to 22, 12 to 26, 10, 75.0);

    internal val startValue get() = start.first * 100 + start.second
    internal val peakValue get() = peak.first * 100 + peak.second
    internal val endValue get() = end.first * 100 + end.second
    internal val peakMonthDay get() = peak
}

data class ActiveShower(val shower: MeteorShower, val peak: LocalDate)

object MeteorShowers {
    /** The showers active on the night that starts on [evening], with the date of each one's peak. */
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
