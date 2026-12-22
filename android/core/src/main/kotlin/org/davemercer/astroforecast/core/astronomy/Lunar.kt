// android/core/src/main/kotlin/org/davemercer/astroforecast/core/astronomy/Lunar.kt
//
// Purpose:
//   The Moon's apparent position (Meeus ch. 47) and illuminated fraction (ch. 48).
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.astronomy

import org.davemercer.astroforecast.core.models.Coordinate
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

// Port of Astronomy/Lunar.swift via Lunar.cs: apparent position (Meeus ch. 47) and illuminated fraction (ch. 48).
/** Apparent position (Meeus ch. 47) and illuminated fraction (Meeus ch. 48) of the Moon. */
object Lunar {
    /** The Moon's mean horizontal parallax in degrees. */
    internal const val PARALLAX = 0.95
    /** Kilometres in an astronomical unit. */
    private const val KILOMETRES_PER_AU = 149_597_870.7

    /**
     * The Moon's apparent geocentric equatorial position.
     *
     * @param julianDay The Julian Day.
     * @return Right ascension and declination, degrees.
     */
    fun equatorial(julianDay: Double): Equatorial = position(julianDay).first

    /**
     * Altitude of the Moon's centre in degrees, with an approximate topocentric parallax correction and no
     * refraction.
     *
     * @param time The moment, Unix seconds.
     * @param coordinate The observer.
     * @return The altitude, degrees.
     */
    fun altitude(time: Double, coordinate: Coordinate): Double {
        val geocentric = AstroMath.horizontal(equatorial(AstroMath.julianDay(time)), time, coordinate)
        return geocentric - PARALLAX * cos(AstroMath.radians(geocentric))
    }

    /**
     * Illuminated fraction of the Moon's disk, 0...1 (Meeus 48.2, 48.3 and 48.1).
     *
     * @param time The moment, Unix seconds.
     * @return The illuminated fraction, 0...1.
     */
    fun illumination(time: Double): Double {
        val julianDay = AstroMath.julianDay(time)
        val moon = position(julianDay)
        val sun = Solar.position(julianDay)
        val sunDistance = sun.second * KILOMETRES_PER_AU

        val moonDec = AstroMath.radians(moon.first.declination)
        val sunDec = AstroMath.radians(sun.first.declination)
        val raDifference = AstroMath.radians(sun.first.rightAscension - moon.first.rightAscension)
        val cosElongation = sin(sunDec) * sin(moonDec) + cos(sunDec) * cos(moonDec) * cos(raDifference)
        val elongation = acos(min(1.0, max(-1.0, cosElongation)))
        val phaseAngle = atan2(sunDistance * sin(elongation), moon.second - sunDistance * cos(elongation))
        return (1 + cos(phaseAngle)) / 2
    }

    /**
     * Apparent equatorial position and Earth–Moon distance in km (Meeus ch. 47).
     *
     * @param julianDay The Julian Day.
     * @return The position and the distance in kilometres.
     */
    internal fun position(julianDay: Double): Pair<Equatorial, Double> {
        val t = AstroMath.centuries(julianDay)
        val t2 = t * t
        val t3 = t2 * t
        val t4 = t3 * t

        val meanLongitude = 218.3164477 + 481267.88123421 * t - 0.0015786 * t2 + t3 / 538_841 - t4 / 65_194_000
        val elongation = 297.8501921 + 445267.1114034 * t - 0.0018819 * t2 + t3 / 545_868 - t4 / 113_065_000
        val sunAnomaly = 357.5291092 + 35999.0502909 * t - 0.0001536 * t2 + t3 / 24_490_000
        val moonAnomaly = 134.9633964 + 477198.8675055 * t + 0.0087414 * t2 + t3 / 69_699 - t4 / 14_712_000
        val latitudeArgument = 93.2720950 + 483202.0175233 * t - 0.0036539 * t2 - t3 / 3_526_000 + t4 / 863_310_000
        val a1 = 119.75 + 131.849 * t
        val a2 = 53.09 + 479264.290 * t
        val a3 = 313.45 + 481266.484 * t
        val e = 1 - 0.002516 * t - 0.0000074 * t2

        /**
         * A term's angle: its multiples of D, M, M′ and F, summed.
         *
         * @param term The series term.
         * @return The angle, radians.
         */
        fun argument(term: PeriodicTerm): Double = AstroMath.radians(
            term.d * elongation + term.m * sunAnomaly + term.mp * moonAnomaly + term.f * latitudeArgument,
        )
        /**
         * The Earth-orbit eccentricity factor E (or E²) for terms with M (or 2M).
         *
         * @param term The series term.
         * @return The factor; 1 for a term without M.
         */
        fun eccentricityFactor(term: PeriodicTerm): Double = when (abs(term.m)) {
            1.0 -> e
            2.0 -> e * e
            else -> 1.0
        }

        var sumL = 0.0
        var sumR = 0.0
        var sumB = 0.0
        for (term in LONGITUDE_DISTANCE_TERMS) {
            val factor = eccentricityFactor(term)
            val angle = argument(term)
            sumL += term.coefficient * factor * sin(angle)
            sumR += term.distanceCoefficient * factor * cos(angle)
        }
        for (term in LATITUDE_TERMS) sumB += term.coefficient * eccentricityFactor(term) * sin(argument(term))

        /**
         * The sine of an angle in degrees.
         *
         * @param degrees The angle, degrees.
         * @return The sine, -1 to 1.
         */
        fun sinDeg(degrees: Double): Double = sin(AstroMath.radians(degrees))
        sumL += 3958 * sinDeg(a1) + 1962 * sinDeg(meanLongitude - latitudeArgument) + 318 * sinDeg(a2)
        sumB += -2235 * sinDeg(meanLongitude) + 382 * sinDeg(a3) +
            175 * sinDeg(a1 - latitudeArgument) + 175 * sinDeg(a1 + latitudeArgument) +
            127 * sinDeg(meanLongitude - moonAnomaly) - 115 * sinDeg(meanLongitude + moonAnomaly)

        val nutation = AstroMath.nutation(t)
        val longitude = meanLongitude + sumL / 1_000_000 + nutation.first
        val latitude = sumB / 1_000_000
        val obliquity = AstroMath.meanObliquity(t) + nutation.second
        val distance = 385000.56 + sumR / 1000
        return Pair(AstroMath.toEquatorial(longitude, latitude, obliquity), distance)
    }

    /**
     * One row of Meeus Table 47.A or 47.B: multiples of D, M, M′, F and the coefficients.
     *
     * @property d The multiple of D (the Moon's mean elongation).
     * @property m The multiple of M (the Sun's mean anomaly).
     * @property mp The multiple of M′ (the Moon's mean anomaly).
     * @property f The multiple of F (the Moon's argument of latitude).
     * @property coefficient The longitude (or latitude) coefficient, 1e-6 degree.
     * @property distanceCoefficient The distance coefficient, 1e-3 km (0 in table 47.B).
     */
    private class PeriodicTerm(
        val d: Double, val m: Double, val mp: Double, val f: Double,
        val coefficient: Double, val distanceCoefficient: Double = 0.0,
    ) {
        /**
         * A term from Meeus's integer tables.
         *
         * @param d The multiple of D (the Moon's mean elongation).
         * @param m The multiple of M (the Sun's mean anomaly).
         * @param mp The multiple of M′ (the Moon's mean anomaly).
         * @param f The multiple of F (the Moon's argument of latitude).
         * @param coefficient The longitude (or latitude) coefficient, 1e-6 degree.
         * @param distanceCoefficient The distance coefficient, 1e-3 km (0 in table 47.B).
         */
        constructor(d: Int, m: Int, mp: Int, f: Int, coefficient: Int, distanceCoefficient: Int = 0) :
            this(d.toDouble(), m.toDouble(), mp.toDouble(), f.toDouble(), coefficient.toDouble(), distanceCoefficient.toDouble())
    }

    /** Meeus Table 47.A: Σl (1e-6 degree) and Σr (1e-3 km). */
    private val LONGITUDE_DISTANCE_TERMS = listOf(
        PeriodicTerm(0, 0, 1, 0, 6288774, -20905355),
        PeriodicTerm(2, 0, -1, 0, 1274027, -3699111),
        PeriodicTerm(2, 0, 0, 0, 658314, -2955968),
        PeriodicTerm(0, 0, 2, 0, 213618, -569925),
        PeriodicTerm(0, 1, 0, 0, -185116, 48888),
        PeriodicTerm(0, 0, 0, 2, -114332, -3149),
        PeriodicTerm(2, 0, -2, 0, 58793, 246158),
        PeriodicTerm(2, -1, -1, 0, 57066, -152138),
        PeriodicTerm(2, 0, 1, 0, 53322, -170733),
        PeriodicTerm(2, -1, 0, 0, 45758, -204586),
        PeriodicTerm(0, 1, -1, 0, -40923, -129620),
        PeriodicTerm(1, 0, 0, 0, -34720, 108743),
        PeriodicTerm(0, 1, 1, 0, -30383, 104755),
        PeriodicTerm(2, 0, 0, -2, 15327, 10321),
        PeriodicTerm(0, 0, 1, 2, -12528, 0),
        PeriodicTerm(0, 0, 1, -2, 10980, 79661),
        PeriodicTerm(4, 0, -1, 0, 10675, -34782),
        PeriodicTerm(0, 0, 3, 0, 10034, -23210),
        PeriodicTerm(4, 0, -2, 0, 8548, -21636),
        PeriodicTerm(2, 1, -1, 0, -7888, 24208),
        PeriodicTerm(2, 1, 0, 0, -6766, 30824),
        PeriodicTerm(1, 0, -1, 0, -5163, -8379),
        PeriodicTerm(1, 1, 0, 0, 4987, -16675),
        PeriodicTerm(2, -1, 1, 0, 4036, -12831),
        PeriodicTerm(2, 0, 2, 0, 3994, -10445),
        PeriodicTerm(4, 0, 0, 0, 3861, -11650),
        PeriodicTerm(2, 0, -3, 0, 3665, 14403),
        PeriodicTerm(0, 1, -2, 0, -2689, -7003),
        PeriodicTerm(2, 0, -1, 2, -2602, 0),
        PeriodicTerm(2, -1, -2, 0, 2390, 10056),
        PeriodicTerm(1, 0, 1, 0, -2348, 6322),
        PeriodicTerm(2, -2, 0, 0, 2236, -9884),
        PeriodicTerm(0, 1, 2, 0, -2120, 5751),
        PeriodicTerm(0, 2, 0, 0, -2069, 0),
        PeriodicTerm(2, -2, -1, 0, 2048, -4950),
        PeriodicTerm(2, 0, 1, -2, -1773, 4130),
        PeriodicTerm(2, 0, 0, 2, -1595, 0),
        PeriodicTerm(4, -1, -1, 0, 1215, -3958),
        PeriodicTerm(0, 0, 2, 2, -1110, 0),
        PeriodicTerm(3, 0, -1, 0, -892, 3258),
        PeriodicTerm(2, 1, 1, 0, -810, 2616),
        PeriodicTerm(4, -1, -2, 0, 759, -1897),
        PeriodicTerm(0, 2, -1, 0, -713, -2117),
        PeriodicTerm(2, 2, -1, 0, -700, 2354),
        PeriodicTerm(2, 1, -2, 0, 691, 0),
        PeriodicTerm(2, -1, 0, -2, 596, 0),
        PeriodicTerm(4, 0, 1, 0, 549, -1423),
        PeriodicTerm(0, 0, 4, 0, 537, -1117),
        PeriodicTerm(4, -1, 0, 0, 520, -1571),
        PeriodicTerm(1, 0, -2, 0, -487, -1739),
        PeriodicTerm(2, 1, 0, -2, -399, 0),
        PeriodicTerm(0, 0, 2, -2, -381, -4421),
        PeriodicTerm(1, 1, 1, 0, 351, 0),
        PeriodicTerm(3, 0, -2, 0, -340, 0),
        PeriodicTerm(4, 0, -3, 0, 330, 0),
        PeriodicTerm(2, -1, 2, 0, 327, 0),
        PeriodicTerm(0, 2, 1, 0, -323, 1165),
        PeriodicTerm(1, 1, -1, 0, 299, 0),
        PeriodicTerm(2, 0, 3, 0, 294, 0),
        PeriodicTerm(2, 0, -1, -2, 0, 8752),
    )

    /** Meeus Table 47.B: Σb (1e-6 degree). */
    private val LATITUDE_TERMS = listOf(
        PeriodicTerm(0, 0, 0, 1, 5128122),
        PeriodicTerm(0, 0, 1, 1, 280602),
        PeriodicTerm(0, 0, 1, -1, 277693),
        PeriodicTerm(2, 0, 0, -1, 173237),
        PeriodicTerm(2, 0, -1, 1, 55413),
        PeriodicTerm(2, 0, -1, -1, 46271),
        PeriodicTerm(2, 0, 0, 1, 32573),
        PeriodicTerm(0, 0, 2, 1, 17198),
        PeriodicTerm(2, 0, 1, -1, 9266),
        PeriodicTerm(0, 0, 2, -1, 8822),
        PeriodicTerm(2, -1, 0, -1, 8216),
        PeriodicTerm(2, 0, -2, -1, 4324),
        PeriodicTerm(2, 0, 1, 1, 4200),
        PeriodicTerm(2, 1, 0, -1, -3359),
        PeriodicTerm(2, -1, -1, 1, 2463),
        PeriodicTerm(2, -1, 0, 1, 2211),
        PeriodicTerm(2, -1, -1, -1, 2065),
        PeriodicTerm(0, 1, -1, -1, -1870),
        PeriodicTerm(4, 0, -1, -1, 1828),
        PeriodicTerm(0, 1, 0, 1, -1794),
        PeriodicTerm(0, 0, 0, 3, -1749),
        PeriodicTerm(0, 1, -1, 1, -1565),
        PeriodicTerm(1, 0, 0, 1, -1491),
        PeriodicTerm(0, 1, 1, 1, -1475),
        PeriodicTerm(0, 1, 1, -1, -1410),
        PeriodicTerm(0, 1, 0, -1, -1344),
        PeriodicTerm(1, 0, 0, -1, -1335),
        PeriodicTerm(0, 0, 3, 1, 1107),
        PeriodicTerm(4, 0, 0, -1, 1021),
        PeriodicTerm(4, 0, -1, 1, 833),
        PeriodicTerm(0, 0, 1, -3, 777),
        PeriodicTerm(4, 0, -2, 1, 671),
        PeriodicTerm(2, 0, 0, -3, 607),
        PeriodicTerm(2, 0, 2, -1, 596),
        PeriodicTerm(2, -1, 1, -1, 491),
        PeriodicTerm(2, 0, -2, 1, -451),
        PeriodicTerm(0, 0, 3, -1, 439),
        PeriodicTerm(2, 0, 2, 1, 422),
        PeriodicTerm(2, 0, -3, -1, 421),
        PeriodicTerm(2, 1, -1, 1, -366),
        PeriodicTerm(2, 1, 0, 1, -351),
        PeriodicTerm(4, 0, 0, 1, 331),
        PeriodicTerm(2, -1, 1, 1, 315),
        PeriodicTerm(2, -2, 0, -1, 302),
        PeriodicTerm(0, 0, 1, 3, -283),
        PeriodicTerm(2, 1, 1, -1, -229),
        PeriodicTerm(1, 1, 0, -1, 223),
        PeriodicTerm(1, 1, 0, 1, 223),
        PeriodicTerm(0, 1, -2, -1, -220),
        PeriodicTerm(2, 1, -1, -1, -220),
        PeriodicTerm(1, 0, 1, 1, -185),
        PeriodicTerm(2, -1, -2, -1, 181),
        PeriodicTerm(0, 1, 2, 1, -177),
        PeriodicTerm(4, 0, -2, -1, 176),
        PeriodicTerm(4, -1, -1, -1, 166),
        PeriodicTerm(1, 0, 1, -1, -164),
        PeriodicTerm(4, 0, 1, -1, 132),
        PeriodicTerm(1, 0, -1, -1, -119),
        PeriodicTerm(4, -1, 0, -1, 115),
        PeriodicTerm(2, -2, 0, 1, 107),
    )
}
