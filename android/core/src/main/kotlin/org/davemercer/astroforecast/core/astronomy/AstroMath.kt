// android/core/src/main/kotlin/org/davemercer/astroforecast/core/astronomy/AstroMath.kt
//
// Purpose:
//   Shared astronomy helpers from Meeus (Julian days, sidereal time, nutation, coordinate conversion)
//   and the Sun's position and altitude.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.astronomy

import org.davemercer.astroforecast.core.models.Coordinate
import kotlin.math.PI
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.tan

// Ports of Astronomy/{AstroMath,Solar}.swift via AstroMath.cs (Meeus, Astronomical Algorithms, 2nd ed.; ΔT ignored).
// The operation order follows the Swift and C# code so results agree to the last few bits.

/**
 * Geocentric equatorial coordinates, in degrees.
 *
 * @property rightAscension Right ascension, degrees.
 * @property declination Declination, degrees.
 */
data class Equatorial(val rightAscension: Double, val declination: Double)

/**
 * Shared helpers from Meeus, *Astronomical Algorithms* (2nd ed.). ΔT is ignored throughout: UT is used where
 * Meeus asks for TD.
 */
object AstroMath {
    /** The Julian Day of the Unix epoch, 1970-01-01 00:00 UTC. */
    private const val UNIX_EPOCH_JULIAN_DAY = 2440587.5
    /** The Julian Day of the J2000.0 epoch (2000-01-01 12:00 TT). */
    internal const val J2000 = 2451545.0

    /**
     * Julian Day of an instant (Meeus ch. 7).
     *
     * @param time The moment, Unix seconds.
     * @return Its Julian Day.
     */
    fun julianDay(time: Double): Double = time / 86400 + UNIX_EPOCH_JULIAN_DAY

    /**
     * Altitude in degrees of [position] seen from [coordinate] at [time], without refraction or parallax (Meeus
     * 13.6).
     *
     * @param position The body's equatorial position.
     * @param time The moment, Unix seconds.
     * @param coordinate The observer.
     * @return The altitude, degrees.
     */
    fun horizontal(position: Equatorial, time: Double, coordinate: Coordinate): Double {
        val hourAngle = greenwichMeanSiderealTime(julianDay(time)) + coordinate.longitude - position.rightAscension
        val latitude = radians(coordinate.latitude)
        val declination = radians(position.declination)
        val sinAltitude = sin(latitude) * sin(declination) +
            cos(latitude) * cos(declination) * cos(radians(hourAngle))
        return degrees(asin(min(1.0, max(-1.0, sinAltitude))))
    }

    /**
     * Julian centuries since J2000.0.
     *
     * @param julianDay The Julian Day.
     * @return Julian centuries since J2000.0.
     */
    internal fun centuries(julianDay: Double): Double = (julianDay - J2000) / 36525

    /**
     * Mean sidereal time at Greenwich, degrees (Meeus 12.4).
     *
     * @param julianDay The Julian Day.
     * @return The sidereal time, degrees in [0, 360).
     */
    internal fun greenwichMeanSiderealTime(julianDay: Double): Double {
        val t = centuries(julianDay)
        return normalized(
            280.46061837 + 360.98564736629 * (julianDay - J2000) +
                0.000387933 * t * t - t * t * t / 38_710_000,
        )
    }

    /**
     * Nutation in longitude and obliquity, degrees (Meeus ch. 22, 0.5″).
     *
     * @param t Julian centuries since J2000.0.
     * @return The nutation in longitude and in obliquity, degrees.
     */
    internal fun nutation(t: Double): Pair<Double, Double> {
        val node = radians(125.04452 - 1934.136261 * t)
        val sunLongitude = radians(280.4665 + 36000.7698 * t)
        val moonLongitude = radians(218.3165 + 481267.8813 * t)
        val longitude = -17.20 * sin(node) - 1.32 * sin(2 * sunLongitude) -
            0.23 * sin(2 * moonLongitude) + 0.21 * sin(2 * node)
        val obliquity = 9.20 * cos(node) + 0.57 * cos(2 * sunLongitude) +
            0.10 * cos(2 * moonLongitude) - 0.09 * cos(2 * node)
        return Pair(longitude / 3600, obliquity / 3600)
    }

    /**
     * Mean obliquity of the ecliptic, degrees (Meeus 22.2).
     *
     * @param t Julian centuries since J2000.0.
     * @return The mean obliquity, degrees.
     */
    internal fun meanObliquity(t: Double): Double =
        23 + 26 / 60.0 + (21.448 - 46.8150 * t - 0.00059 * t * t + 0.001813 * t * t * t) / 3600

    /**
     * Apparent ecliptic to equatorial coordinates (Meeus 13.3 and 13.4).
     *
     * @param longitude Ecliptic longitude, degrees.
     * @param latitude Ecliptic latitude, degrees.
     * @param obliquity The obliquity of the ecliptic, degrees.
     * @return The right ascension and declination, degrees.
     */
    internal fun toEquatorial(longitude: Double, latitude: Double, obliquity: Double): Equatorial {
        val lambda = radians(longitude)
        val beta = radians(latitude)
        val epsilon = radians(obliquity)
        val rightAscension = atan2(sin(lambda) * cos(epsilon) - tan(beta) * sin(epsilon), cos(lambda))
        val declination = asin(sin(beta) * cos(epsilon) + cos(beta) * sin(epsilon) * sin(lambda))
        return Equatorial(normalized(degrees(rightAscension)), degrees(declination))
    }

    /**
     * Reduces an angle to [0, 360). Kotlin's `%` on Double is fmod, like Swift's `truncatingRemainder`.
     *
     * @param angle An angle, degrees.
     * @return The same angle in [0, 360).
     */
    internal fun normalized(angle: Double): Double {
        val reduced = angle % 360
        return if (reduced < 0) reduced + 360 else reduced
    }

    /**
     * Converts degrees to radians.
     *
     * @param degrees An angle in degrees.
     * @return The angle in radians.
     */
    internal fun radians(degrees: Double): Double = degrees * PI / 180
    /**
     * Converts radians to degrees.
     *
     * @param radians An angle in radians.
     * @return The angle in degrees.
     */
    internal fun degrees(radians: Double): Double = radians * 180 / PI
}

/** Apparent position of the Sun, Meeus ch. 25 low-precision method (~0.01°). */
object Solar {
    /**
     * The Sun's apparent equatorial position.
     *
     * @param julianDay The Julian Day.
     * @return Right ascension and declination, degrees.
     */
    fun equatorial(julianDay: Double): Equatorial = position(julianDay).first

    /**
     * Geometric altitude of the Sun's centre in degrees, ignoring refraction and parallax.
     *
     * @param time The moment, Unix seconds.
     * @param coordinate The observer.
     * @return The altitude, degrees.
     */
    fun altitude(time: Double, coordinate: Coordinate): Double =
        AstroMath.horizontal(equatorial(AstroMath.julianDay(time)), time, coordinate)

    /**
     * Apparent equatorial position and Earth–Sun distance in AU.
     *
     * @param julianDay The Julian Day.
     * @return The position and the distance in AU.
     */
    internal fun position(julianDay: Double): Pair<Equatorial, Double> {
        val t = AstroMath.centuries(julianDay)
        val meanLongitude = 280.46646 + 36000.76983 * t + 0.0003032 * t * t
        val meanAnomaly = 357.52911 + 35999.05029 * t - 0.0001537 * t * t
        val eccentricity = 0.016708634 - 0.000042037 * t - 0.0000001267 * t * t
        val m = AstroMath.radians(meanAnomaly)
        val center = (1.914602 - 0.004817 * t - 0.000014 * t * t) * sin(m) +
            (0.019993 - 0.000101 * t) * sin(2 * m) +
            0.000289 * sin(3 * m)
        val trueLongitude = meanLongitude + center
        val trueAnomaly = AstroMath.radians(meanAnomaly + center)
        val distance = 1.000001018 * (1 - eccentricity * eccentricity) / (1 + eccentricity * cos(trueAnomaly))

        val node = AstroMath.radians(125.04 - 1934.136 * t)
        val apparentLongitude = trueLongitude - 0.00569 - 0.00478 * sin(node)
        val obliquity = AstroMath.meanObliquity(t) + 0.00256 * cos(node)
        return Pair(AstroMath.toEquatorial(apparentLongitude, 0.0, obliquity), distance)
    }
}
