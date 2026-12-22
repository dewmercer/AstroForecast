// android/core/src/main/kotlin/org/davemercer/astroforecast/core/sky/Planets.kt
//
// Purpose:
//   Planet positions from orbital elements, for What's up.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.sky

import org.davemercer.astroforecast.core.astronomy.AstroMath
import org.davemercer.astroforecast.core.astronomy.Equatorial
import org.davemercer.astroforecast.core.models.Coordinate
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

// Port of Sky/Planets.swift via Planets.cs.

/** The planets the app looks for (the naked-eye ones and the two ice giants). */
enum class Planet {
    /** The planets, from the Sun outwards. */
    Mercury, Venus, Mars, Jupiter, Saturn, Uranus, Neptune,
}

/** Planet positions from JPL's Keplerian elements and their rates (Standish, table 1, 1800–2050). */
object Planets {
    // a, e, I, L, ϖ, Ω and each one's rate per Julian century.
    /**
     * One planet's orbital elements at J2000 and their rates per Julian century.
     *
     * @property a Semi-major axis (AU) and its rate.
     * @property aRate The semi-major axis's rate, AU per century.
     * @property e Eccentricity and its rate.
     * @property eRate The eccentricity's rate per century.
     * @property i Inclination (degrees) and its rate.
     * @property iRate The inclination's rate, degrees per century.
     * @property l Mean longitude (degrees) and its rate.
     * @property lRate The mean longitude's rate, degrees per century.
     * @property perihelion Longitude of perihelion (degrees) and its rate.
     * @property perihelionRate The perihelion's rate, degrees per century.
     * @property node Longitude of the ascending node (degrees) and its rate.
     * @property nodeRate The node's rate, degrees per century.
     */
    private class Elements(
        val a: Double, val aRate: Double, val e: Double, val eRate: Double, val i: Double, val iRate: Double,
        val l: Double, val lRate: Double, val perihelion: Double, val perihelionRate: Double, val node: Double, val nodeRate: Double,
    )

    /** The Earth–Moon barycentre's elements, for the geocentric view. */
    private val EARTH = Elements(1.00000261, 0.00000562, 0.01671123, -0.00004392, -0.00001531, -0.01294668,
        100.46457166, 35999.37244981, 102.93768193, 0.32327364, 0.0, 0.0)

    /**
     * A planet's orbital elements.
     *
     * @param planet The planet.
     * @return Its elements and rates.
     */
    private fun of(planet: Planet): Elements = when (planet) {
        Planet.Mercury -> Elements(0.38709927, 0.00000037, 0.20563593, 0.00001906, 7.00497902, -0.00594749,
            252.25032350, 149472.67411175, 77.45779628, 0.16047689, 48.33076593, -0.12534081)
        Planet.Venus -> Elements(0.72333566, 0.00000390, 0.00677672, -0.00004107, 3.39467605, -0.00078890,
            181.97909950, 58517.81538729, 131.60246718, 0.00268329, 76.67984255, -0.27769418)
        Planet.Mars -> Elements(1.52371034, 0.00001847, 0.09339410, 0.00007882, 1.84969142, -0.00813131,
            -4.55343205, 19140.30268499, -23.94362959, 0.44441088, 49.55953891, -0.29257343)
        Planet.Jupiter -> Elements(5.20288700, -0.00011607, 0.04838624, -0.00013253, 1.30439695, -0.00183714,
            34.39644051, 3034.74612775, 14.72847983, 0.21252668, 100.47390909, 0.20469106)
        Planet.Saturn -> Elements(9.53667594, -0.00125060, 0.05386179, -0.00050991, 2.48599187, 0.00193609,
            49.95424423, 1222.49362201, 92.59887831, -0.41897216, 113.66242448, -0.28867794)
        Planet.Uranus -> Elements(19.18916464, -0.00196176, 0.04725744, -0.00004397, 0.77263783, -0.00242939,
            313.23810451, 428.48202785, 170.95427630, 0.40805281, 74.01692503, 0.04240589)
        Planet.Neptune -> Elements(30.06992276, 0.00026291, 0.00859048, 0.00005105, 1.77004347, 0.00035372,
            -55.12002969, 218.45945325, 44.96476227, -0.32241464, 131.78422574, -0.00508664)
    }

    /**
     * Heliocentric ecliptic position (J2000 ecliptic and equinox), in AU.
     *
     * @param el The orbital elements.
     * @param t Julian centuries since J2000.0.
     * @return The x, y and z coordinates, AU.
     */
    private fun heliocentric(el: Elements, t: Double): Triple<Double, Double, Double> {
        val a = el.a + el.aRate * t
        val e = el.e + el.eRate * t
        val i = AstroMath.radians(el.i + el.iRate * t)
        val l = el.l + el.lRate * t
        val perihelion = el.perihelion + el.perihelionRate * t
        val nodeDegrees = el.node + el.nodeRate * t
        val node = AstroMath.radians(nodeDegrees)
        val argument = AstroMath.radians(perihelion - nodeDegrees)
        var meanAnomaly = AstroMath.normalized(l - perihelion)
        if (meanAnomaly > 180) meanAnomaly -= 360
        val m = AstroMath.radians(meanAnomaly)
        var eccentric = m + e * sin(m)
        repeat(8) { eccentric -= (eccentric - e * sin(eccentric) - m) / (1 - e * cos(eccentric)) }
        val xOrbit = a * (cos(eccentric) - e)
        val yOrbit = a * sqrt(1 - e * e) * sin(eccentric)
        val cw = cos(argument)
        val sw = sin(argument)
        val cn = cos(node)
        val sn = sin(node)
        val ci = cos(i)
        val si = sin(i)
        return Triple(
            (cw * cn - sw * sn * ci) * xOrbit + (-sw * cn - cw * sn * ci) * yOrbit,
            (cw * sn + sw * cn * ci) * xOrbit + (-sw * sn + cw * cn * ci) * yOrbit,
            sw * si * xOrbit + cw * si * yOrbit,
        )
    }

    /**
     * Geocentric RA and Dec, referred to the equinox of date (precession in longitude applied).
     *
     * @param planet The planet.
     * @param julianDay The Julian Day.
     * @return Its geocentric right ascension and declination, degrees.
     */
    fun equatorial(planet: Planet, julianDay: Double): Equatorial {
        val t = AstroMath.centuries(julianDay)
        val p = heliocentric(of(planet), t)
        val e = heliocentric(EARTH, t)
        val x = p.first - e.first
        val y = p.second - e.second
        val z = p.third - e.third
        val longitude = AstroMath.degrees(atan2(y, x)) + 1.396971 * t
        val latitude = AstroMath.degrees(atan2(z, sqrt(x * x + y * y)))
        return AstroMath.toEquatorial(longitude, latitude, AstroMath.meanObliquity(t))
    }

    /**
     * Altitude in degrees, without refraction. [time] is Unix seconds.
     *
     * @param planet The planet.
     * @param time The moment, Unix seconds.
     * @param coordinate The observer.
     * @return The altitude, degrees.
     */
    fun altitude(planet: Planet, time: Double, coordinate: Coordinate): Double =
        AstroMath.horizontal(equatorial(planet, AstroMath.julianDay(time)), time, coordinate)
}
