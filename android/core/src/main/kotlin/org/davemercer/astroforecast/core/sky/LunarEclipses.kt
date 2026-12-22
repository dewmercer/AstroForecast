// android/core/src/main/kotlin/org/davemercer/astroforecast/core/sky/LunarEclipses.kt
//
// Purpose:
//   Finds umbral lunar eclipses visible during a night.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.sky

import org.davemercer.astroforecast.core.astronomy.AstroMath
import org.davemercer.astroforecast.core.astronomy.Equatorial
import org.davemercer.astroforecast.core.astronomy.Lunar
import org.davemercer.astroforecast.core.astronomy.Solar
import org.davemercer.astroforecast.core.models.Interval
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

// Port of Sky/LunarEclipses.swift via LunarEclipses.cs. Times are Unix seconds.

/** Whether the Moon passes partly or wholly into Earth's umbra. */
enum class EclipseKind {
    /** The Moon passes partly into the umbra. */
    Partial,
    /** The Moon passes wholly into the umbra. */
    Total,
}

/**
 * One umbral lunar eclipse and its contact times.
 *
 * @property kind Partial (the Moon partly in the umbra) or total (wholly in it).
 * @property partialStart When the Moon first and last touches the umbra.
 * @property greatest The moment of greatest eclipse.
 * @property partialEnd When the Moon last touches the umbra.
 * @property totality When the Moon is wholly inside the umbra; null for a partial eclipse.
 */
data class LunarEclipse(val kind: EclipseKind, val partialStart: Double, val greatest: Double, val partialEnd: Double, val totality: Interval?) {
    /** From first to last contact with the umbra. */
    val partialPhase: Interval get() = Interval(partialStart, partialEnd)
}

/** Umbral (partial and total) lunar eclipses, from the Moon's distance to the centre of Earth's shadow. */
object LunarEclipses {
    /**
     * The Moon's distance from the shadow's centre, and the umbra's and the Moon's radii, in degrees.
     *
     * @property distance The Moon's distance from the shadow's centre, degrees.
     * @property umbra The umbra's radius, degrees.
     * @property moon The Moon's radius, degrees.
     */
    private class Separation(val distance: Double, val umbra: Double, val moon: Double)

    /**
     * Eclipses whose greatest moment falls in [start, end], in time order.
     *
     * @param start The start of the span searched, Unix seconds.
     * @param end Its end, Unix seconds.
     * @return The eclipses found; empty when there are none.
     */
    fun inRange(start: Double, end: Double): List<LunarEclipse> {
        val step = 3600.0
        val found = mutableListOf<LunarEclipse>()
        var previous = (start - step) to separation(start - step).distance
        var current = start to separation(start).distance
        while (current.first <= end) {
            val nextTime = current.first + step
            val next = separation(nextTime).distance
            if (current.second <= previous.second && current.second < next && current.second < 2) {
                val eclipse = find(previous.first, nextTime)
                if (eclipse != null && eclipse.greatest >= start && eclipse.greatest <= end) found.add(eclipse)
            }
            previous = current
            current = nextTime to next
        }
        return found
    }

    /**
     * The Moon's distance from the shadow's centre, and the umbra's and the Moon's radii, in degrees.
     *
     * @param time The moment, Unix seconds.
     * @return The distance and the two radii, in degrees.
     */
    private fun separation(time: Double): Separation {
        val jd = AstroMath.julianDay(time)
        val moon = Lunar.position(jd)
        val sun = Solar.position(jd)
        val shadow = Equatorial(AstroMath.normalized(sun.first.rightAscension + 180), -sun.first.declination)
        /**
         * Degrees to radians.
         *
         * @param d The angle, degrees.
         * @return The angle, radians.
         */
        fun r(d: Double) = AstroMath.radians(d)
        val cosine = sin(r(moon.first.declination)) * sin(r(shadow.declination)) +
            cos(r(moon.first.declination)) * cos(r(shadow.declination)) * cos(r(moon.first.rightAscension - shadow.rightAscension))
        val distance = AstroMath.degrees(acos(cosine.coerceIn(-1.0, 1.0)))
        val moonParallax = AstroMath.degrees(asin(6378.14 / moon.second))
        val sunParallax = 8.794 / 3600 / sun.second
        val sunRadius = 959.63 / 3600 / sun.second
        val umbra = 1.02 * (moonParallax + sunParallax - sunRadius)
        return Separation(distance, umbra, 0.272481 * moonParallax)
    }

    /**
     * Finds the eclipse (if any) around a minimum of the Moon's distance from the shadow's centre.
     *
     * @param start Before the minimum, Unix seconds.
     * @param end After the minimum, Unix seconds.
     * @return The eclipse with its contact times, or null when the Moon misses the umbra.
     */
    private fun find(start: Double, end: Double): LunarEclipse? {
        var a = start
        var b = end
        val ratio = (sqrt(5.0) - 1) / 2
        while (b - a > 10) {
            val c = b - ratio * (b - a)
            val d = a + ratio * (b - a)
            if (separation(c).distance < separation(d).distance) b = d else a = c
        }
        val greatest = (a + b) / 2
        val middle = separation(greatest)
        if (middle.distance >= middle.umbra + middle.moon) return null
        val touching = { t: Double -> separation(t).let { it.distance < it.umbra + it.moon } }
        val inside = { t: Double -> separation(t).let { it.distance < it.umbra - it.moon } }
        val totality = if (middle.distance < middle.umbra - middle.moon) {
            Interval(boundary(greatest, -1.0, inside), boundary(greatest, 1.0, inside))
        } else {
            null
        }
        return LunarEclipse(
            if (totality == null) EclipseKind.Partial else EclipseKind.Total,
            boundary(greatest, -1.0, touching), greatest, boundary(greatest, 1.0, touching), totality,
        )
    }

    /**
     * The last moment, stepping from `time` in `direction`, at which `condition` still holds (to a few seconds).
     *
     * @param time The moment to step from, Unix seconds.
     * @param direction −1 to step back in time, +1 forward.
     * @param condition The test that must hold.
     * @return The last instant at which it holds.
     */
    private fun boundary(time: Double, direction: Double, condition: (Double) -> Boolean): Double {
        var inner: Double
        var outer = time
        do {
            inner = outer
            outer += direction * 15 * 60
        } while (condition(outer))
        while (abs(outer - inner) > 5) {
            val middle = (inner + outer) / 2
            if (condition(middle)) inner = middle else outer = middle
        }
        return inner
    }
}
