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

enum class EclipseKind { Partial, Total }

data class LunarEclipse(val kind: EclipseKind, val partialStart: Double, val greatest: Double, val partialEnd: Double, val totality: Interval?) {
    val partialPhase: Interval get() = Interval(partialStart, partialEnd)
}

/** Umbral (partial and total) lunar eclipses, from the Moon's distance to the centre of Earth's shadow. */
object LunarEclipses {
    private class Separation(val distance: Double, val umbra: Double, val moon: Double)

    /** Eclipses whose greatest moment falls in [start, end], in time order. */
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

    private fun separation(time: Double): Separation {
        val jd = AstroMath.julianDay(time)
        val moon = Lunar.position(jd)
        val sun = Solar.position(jd)
        val shadow = Equatorial(AstroMath.normalized(sun.first.rightAscension + 180), -sun.first.declination)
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
