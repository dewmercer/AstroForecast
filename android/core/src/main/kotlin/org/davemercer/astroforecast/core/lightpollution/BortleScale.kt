// android/core/src/main/kotlin/org/davemercer/astroforecast/core/lightpollution/BortleScale.kt
//
// Purpose:
//   Converts the World Atlas artificial sky brightness (mcd/m²) to a Bortle class 1 to 9, through the sky's total
//   brightness in magnitudes per square arcsecond. Port of LightPollution/BortleScale.swift.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.lightpollution

import kotlin.math.log10
import kotlin.math.max

/** The brightness-to-Bortle conversion. */
object BortleScale {
    /** The natural sky background, mcd/m². */
    private const val NATURAL_BACKGROUND = 0.174

    /** The luminance of a magnitude-0 source per square arcsecond, cd/m². */
    private const val ZERO_MAGNITUDE_LUMINANCE = 1.08e5

    /** The darkest sky brightness (SQM, mag/arcsec²) of each class 1 to 8; anything brighter is class 9. */
    private val bandEdges = listOf(21.97 to 1, 21.89 to 2, 21.69 to 3, 20.49 to 4, 19.50 to 5, 18.94 to 6, 18.38 to 7, 17.80 to 8)

    /**
     * The total sky brightness for an artificial brightness.
     *
     * @param artificial The artificial brightness, mcd/m² (0 or more).
     * @return The sky brightness, magnitudes per square arcsecond.
     */
    private fun skyBrightness(artificial: Double): Double =
        -2.5 * log10((artificial + NATURAL_BACKGROUND) / 1000 / ZERO_MAGNITUDE_LUMINANCE)

    /**
     * The Bortle class for an artificial sky brightness. Negative and NaN values read as no artificial light.
     *
     * @param value The artificial brightness, mcd/m².
     * @return The class, 1 (darkest) to 9.
     */
    fun bortleClass(value: Double): Int {
        val sqm = skyBrightness(if (value.isNaN()) 0.0 else max(value, 0.0))
        return bandEdges.firstOrNull { sqm >= it.first }?.second ?: 9
    }
}
