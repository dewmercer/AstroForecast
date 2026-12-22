// android/core/src/main/kotlin/org/davemercer/astroforecast/core/astronomy/MoonRiseSet.kt
//
// Purpose:
//   The Moon's rises and sets over a night, sampled and bisected.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.astronomy

import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Interval
import kotlin.math.cos

// Port of Astronomy/MoonRiseSet.swift via MoonRiseSet.cs.

/** Whether the Moon rises or sets. */
enum class MoonEventKind {
    /** The Moon rises. */
    Rise,
    /** The Moon sets. */
    Set,
}

/**
 * The Moon rising above or setting below the horizon.
 *
 * @property kind Rise or set.
 * @property time When it happens.
 */
data class MoonEvent(val kind: MoonEventKind, val time: Double)

/**
 * The Moon over one night window: up at the start, its rises and sets in order, and how lit it is while up.
 *
 * @property isUpAtStart Whether the Moon is above the horizon at the start of the window.
 * @property events Rises and sets inside the window, in time order (0, 1 or 2 at most latitudes).
 * @property illumination Mean illuminated fraction, 0...1, while the Moon is above the horizon in the window;
 *     null when it never is.
 */
data class MoonNight(val isUpAtStart: Boolean, val events: List<MoonEvent>, val illumination: Double?) {
    /** Up for the whole window: no events and up at the start. */
    val isUpAllNight: Boolean get() = events.isEmpty() && isUpAtStart
    /** Below the horizon for the whole window. */
    val isDownAllNight: Boolean get() = events.isEmpty() && !isUpAtStart

    /**
     * Whether the Moon is up at [time], from the last event at or before it.
     *
     * @param time The moment, Unix seconds.
     * @return True when the Moon is up.
     */
    fun isUp(time: Double): Boolean {
        val last = events.lastOrNull { it.time <= time }
        return last?.let { it.kind == MoonEventKind.Rise } ?: isUpAtStart
    }

    /**
     * Whether the Moon is up at any moment of [interval].
     *
     * @param interval The span.
     * @return True when it is.
     */
    fun isUpDuring(interval: Interval): Boolean =
        isUp(interval.start) || events.any { it.time > interval.start && it.time < interval.end }

    /**
     * The first event strictly after [time].
     *
     * @param time The moment, Unix seconds.
     * @return The next rise or set, or null.
     */
    fun nextEvent(time: Double): MoonEvent? = events.firstOrNull { it.time > time }
}

/** The Moon's rise and set, sampled and bisected over a night. */
object MoonRiseSet {
    /** Meeus's h0 for the Moon with π ≈ 0.95°: a geocentric altitude. */
    internal val GEOCENTRIC_HORIZON_ALTITUDE = 0.7275 * Lunar.PARALLAX - 34.0 / 60

    /**
     * The altitude of the Moon's centre, as [Lunar.altitude] gives it, at rise and set: about −0.83°
     * (the parallax is already subtracted by `altitude`, so it is subtracted here too).
     */
    val HORIZON_ALTITUDE = GEOCENTRIC_HORIZON_ALTITUDE - Lunar.PARALLAX * cos(AstroMath.radians(GEOCENTRIC_HORIZON_ALTITUDE))

    /** How often the altitude is sampled, seconds. */
    private const val SAMPLE_STEP = 600.0
    /** How closely each crossing is bisected, seconds. */
    private const val PRECISION = 60.0

    /**
     * Rises and sets in [interval]: samples every 10 minutes, bisecting each crossing of [HORIZON_ALTITUDE] to a
     * minute.
     *
     * @param interval The night window.
     * @param coordinate The observer.
     * @return The Moon over the window.
     */
    fun riseAndSet(interval: Interval, coordinate: Coordinate): MoonNight {
        /**
         * Whether the Moon is above the horizon.
         *
         * @param time The time, Unix seconds.
         * @return True when it is up.
         */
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

    /**
     * Bisects to within [PRECISION], returning the midpoint.
     *
     * @param start The sample before the crossing, Unix seconds.
     * @param end The sample after it, Unix seconds.
     * @param wasUp Whether the Moon was up at [start].
     * @param isUp Tests whether the Moon is up at an instant.
     * @return The midpoint of the last interval, Unix seconds.
     */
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
