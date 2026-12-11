package org.davemercer.astroforecast.core.astronomy

import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Interval
import kotlin.math.cos

// Port of Astronomy/MoonRiseSet.swift via MoonRiseSet.cs.

enum class MoonEventKind { Rise, Set }

/** The Moon rising above or setting below the horizon. */
data class MoonEvent(val kind: MoonEventKind, val time: Double)

/** The Moon over one night window: up at the start, its rises and sets in order, and how lit it is while up. */
data class MoonNight(val isUpAtStart: Boolean, val events: List<MoonEvent>, val illumination: Double?) {
    val isUpAllNight: Boolean get() = events.isEmpty() && isUpAtStart
    val isDownAllNight: Boolean get() = events.isEmpty() && !isUpAtStart

    /** Whether the Moon is up at [time], from the last event at or before it. */
    fun isUp(time: Double): Boolean {
        val last = events.lastOrNull { it.time <= time }
        return last?.let { it.kind == MoonEventKind.Rise } ?: isUpAtStart
    }

    /** Whether the Moon is up at any moment of [interval]. */
    fun isUpDuring(interval: Interval): Boolean =
        isUp(interval.start) || events.any { it.time > interval.start && it.time < interval.end }

    /** The first event strictly after [time]. */
    fun nextEvent(time: Double): MoonEvent? = events.firstOrNull { it.time > time }
}

object MoonRiseSet {
    /** Meeus's h0 for the Moon with π ≈ 0.95°: a geocentric altitude. */
    internal val GEOCENTRIC_HORIZON_ALTITUDE = 0.7275 * Lunar.PARALLAX - 34.0 / 60

    /**
     * The altitude of the Moon's centre, as [Lunar.altitude] gives it, at rise and set: about −0.83°
     * (the parallax is already subtracted by `altitude`, so it is subtracted here too).
     */
    val HORIZON_ALTITUDE = GEOCENTRIC_HORIZON_ALTITUDE - Lunar.PARALLAX * cos(AstroMath.radians(GEOCENTRIC_HORIZON_ALTITUDE))

    private const val SAMPLE_STEP = 600.0
    private const val PRECISION = 60.0

    /** Rises and sets in [interval]: samples every 10 minutes, bisecting each crossing of [HORIZON_ALTITUDE] to a minute. */
    fun riseAndSet(interval: Interval, coordinate: Coordinate): MoonNight {
        fun isUp(time: Double) = Lunar.altitude(time, coordinate) > HORIZON_ALTITUDE
        val times = mutableListOf<Double>()
        var t = interval.start
        while (t < interval.end) {
            times.add(t)
            t += SAMPLE_STEP
        }
        times.add(interval.end)
        val samples = times.map { it to isUp(it) }

        val events = mutableListOf<MoonEvent>()
        for (i in 1 until samples.size) {
            val (beforeTime, beforeUp) = samples[i - 1]
            val (afterTime, afterUp) = samples[i]
            if (beforeUp == afterUp) continue
            val time = crossing(beforeTime, afterTime, beforeUp, ::isUp)
            events.add(MoonEvent(if (afterUp) MoonEventKind.Rise else MoonEventKind.Set, time))
        }

        val upTimes = samples.filter { it.second }.map { it.first }
        val illumination = if (upTimes.isEmpty()) null else upTimes.map(Lunar::illumination).fold(0.0) { a, b -> a + b } / upTimes.size
        return MoonNight(samples.isNotEmpty() && samples[0].second, events, illumination)
    }

    /** Bisects to within [PRECISION], returning the midpoint. */
    private fun crossing(start: Double, end: Double, wasUp: Boolean, isUp: (Double) -> Boolean): Double {
        var before = start
        var after = end
        while (after - before > PRECISION) {
            val middle = before + (after - before) / 2
            if (isUp(middle) == wasUp) before = middle else after = middle
        }
        return before + (after - before) / 2
    }
}
