// android/core/src/main/kotlin/org/davemercer/astroforecast/core/sky/DeepSkyCatalog.kt
//
// Purpose:
//   The catalogue of bright deep-sky objects for What's up.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.sky

import org.davemercer.astroforecast.core.astronomy.Equatorial
import kotlin.math.abs

// Port of Sky/DeepSkyCatalog.swift via DeepSkyCatalog.cs (keep the lists the same).

/** The kinds of deep-sky object in the catalogue. */
enum class DeepSkyType {
    /** A galaxy. */
    Galaxy,
    /** A globular star cluster. */
    GlobularCluster,
    /** An open star cluster. */
    OpenCluster,
    /** A diffuse nebula. */
    Nebula,
    /** A planetary nebula. */
    PlanetaryNebula,
    /** A supernova remnant. */
    SupernovaRemnant,
}

/**
 * A deep-sky object at its J2000 position (precession since 2000 doesn't matter for "is it well up tonight").
 *
 * @property id The catalogue designation, e.g. "M31".
 * @property type What kind of object it is.
 * @property position Its J2000 right ascension and declination.
 * @property magnitude Visual magnitude: lower is brighter.
 */
data class DeepSkyObject(val id: String, val type: DeepSkyType, val position: Equatorial, val magnitude: Double) {
    companion object {
        /**
         * From RA h m and Dec ° ′; a declination of "-0° 49′" is written with a negative arcminute, as in the
         * Kit.
         *
         * @param id The catalogue id, e.g. "M31".
         * @param type The kind of object.
         * @param raHours Right ascension, hours.
         * @param raMinutes Right ascension, minutes.
         * @param decDegrees Declination, whole degrees (negative in the south).
         * @param decArcminutes Declination, arcminutes (negative when the degrees are zero in the south).
         * @param magnitude Visual magnitude: lower is brighter.
         * @return The object.
         */
        fun of(id: String, type: DeepSkyType, raHours: Double, raMinutes: Double, decDegrees: Double, decArcminutes: Double, magnitude: Double) =
            DeepSkyObject(
                id, type,
                Equatorial(
                    (raHours + raMinutes / 60) * 15,
                    if (decDegrees < 0 || (decDegrees == 0.0 && decArcminutes < 0)) decDegrees - abs(decArcminutes) / 60 else decDegrees + decArcminutes / 60,
                ),
                magnitude,
            )
    }
}

/** A curated set of the brighter Messier objects. */
object DeepSkyCatalog {
    /** The catalogue, in Messier order. */
    val OBJECTS: List<DeepSkyObject> = listOf(
        DeepSkyObject.of("M1", DeepSkyType.SupernovaRemnant, 5.0, 34.5, 22.0, 1.0, 8.4),
        DeepSkyObject.of("M2", DeepSkyType.GlobularCluster, 21.0, 33.5, -0.0, -49.0, 6.5),
        DeepSkyObject.of("M3", DeepSkyType.GlobularCluster, 13.0, 42.2, 28.0, 23.0, 6.2),
        DeepSkyObject.of("M4", DeepSkyType.GlobularCluster, 16.0, 23.6, -26.0, 32.0, 5.6),
        DeepSkyObject.of("M5", DeepSkyType.GlobularCluster, 15.0, 18.6, 2.0, 5.0, 5.6),
        DeepSkyObject.of("M6", DeepSkyType.OpenCluster, 17.0, 40.3, -32.0, 15.0, 4.2),
        DeepSkyObject.of("M7", DeepSkyType.OpenCluster, 17.0, 53.9, -34.0, 48.0, 3.3),
        DeepSkyObject.of("M8", DeepSkyType.Nebula, 18.0, 3.6, -24.0, 23.0, 6.0),
        DeepSkyObject.of("M10", DeepSkyType.GlobularCluster, 16.0, 57.1, -4.0, 6.0, 6.6),
        DeepSkyObject.of("M11", DeepSkyType.OpenCluster, 18.0, 51.1, -6.0, 16.0, 5.8),
        DeepSkyObject.of("M12", DeepSkyType.GlobularCluster, 16.0, 47.2, -1.0, 57.0, 6.7),
        DeepSkyObject.of("M13", DeepSkyType.GlobularCluster, 16.0, 41.7, 36.0, 28.0, 5.8),
        DeepSkyObject.of("M15", DeepSkyType.GlobularCluster, 21.0, 30.0, 12.0, 10.0, 6.2),
        DeepSkyObject.of("M16", DeepSkyType.Nebula, 18.0, 18.8, -13.0, 47.0, 6.0),
        DeepSkyObject.of("M17", DeepSkyType.Nebula, 18.0, 20.8, -16.0, 11.0, 6.0),
        DeepSkyObject.of("M20", DeepSkyType.Nebula, 18.0, 2.6, -23.0, 2.0, 6.3),
        DeepSkyObject.of("M22", DeepSkyType.GlobularCluster, 18.0, 36.4, -23.0, 54.0, 5.1),
        DeepSkyObject.of("M27", DeepSkyType.PlanetaryNebula, 19.0, 59.6, 22.0, 43.0, 7.5),
        DeepSkyObject.of("M31", DeepSkyType.Galaxy, 0.0, 42.7, 41.0, 16.0, 3.4),
        DeepSkyObject.of("M33", DeepSkyType.Galaxy, 1.0, 33.9, 30.0, 39.0, 5.7),
        DeepSkyObject.of("M35", DeepSkyType.OpenCluster, 6.0, 8.9, 24.0, 20.0, 5.1),
        DeepSkyObject.of("M36", DeepSkyType.OpenCluster, 5.0, 36.1, 34.0, 8.0, 6.0),
        DeepSkyObject.of("M37", DeepSkyType.OpenCluster, 5.0, 52.4, 32.0, 33.0, 5.6),
        DeepSkyObject.of("M38", DeepSkyType.OpenCluster, 5.0, 28.7, 35.0, 50.0, 6.4),
        DeepSkyObject.of("M39", DeepSkyType.OpenCluster, 21.0, 32.2, 48.0, 26.0, 4.6),
        DeepSkyObject.of("M41", DeepSkyType.OpenCluster, 6.0, 46.0, -20.0, 44.0, 4.5),
        DeepSkyObject.of("M42", DeepSkyType.Nebula, 5.0, 35.4, -5.0, 27.0, 4.0),
        DeepSkyObject.of("M44", DeepSkyType.OpenCluster, 8.0, 40.1, 19.0, 59.0, 3.7),
        DeepSkyObject.of("M45", DeepSkyType.OpenCluster, 3.0, 47.0, 24.0, 7.0, 1.6),
        DeepSkyObject.of("M46", DeepSkyType.OpenCluster, 7.0, 41.8, -14.0, 49.0, 6.1),
        DeepSkyObject.of("M47", DeepSkyType.OpenCluster, 7.0, 36.6, -14.0, 30.0, 4.4),
        DeepSkyObject.of("M48", DeepSkyType.OpenCluster, 8.0, 13.8, -5.0, 48.0, 5.5),
        DeepSkyObject.of("M50", DeepSkyType.OpenCluster, 7.0, 3.2, -8.0, 20.0, 5.9),
        DeepSkyObject.of("M51", DeepSkyType.Galaxy, 13.0, 29.9, 47.0, 12.0, 8.4),
        DeepSkyObject.of("M52", DeepSkyType.OpenCluster, 23.0, 24.2, 61.0, 35.0, 7.3),
        DeepSkyObject.of("M55", DeepSkyType.GlobularCluster, 19.0, 40.0, -30.0, 58.0, 6.3),
        DeepSkyObject.of("M57", DeepSkyType.PlanetaryNebula, 18.0, 53.6, 33.0, 2.0, 8.8),
        DeepSkyObject.of("M63", DeepSkyType.Galaxy, 13.0, 15.8, 42.0, 2.0, 8.6),
        DeepSkyObject.of("M64", DeepSkyType.Galaxy, 12.0, 56.7, 21.0, 41.0, 8.5),
        DeepSkyObject.of("M67", DeepSkyType.OpenCluster, 8.0, 51.4, 11.0, 49.0, 6.1),
        DeepSkyObject.of("M81", DeepSkyType.Galaxy, 9.0, 55.6, 69.0, 4.0, 6.9),
        DeepSkyObject.of("M82", DeepSkyType.Galaxy, 9.0, 55.8, 69.0, 41.0, 8.4),
        DeepSkyObject.of("M83", DeepSkyType.Galaxy, 13.0, 37.0, -29.0, 52.0, 7.6),
        DeepSkyObject.of("M87", DeepSkyType.Galaxy, 12.0, 30.8, 12.0, 23.0, 8.6),
        DeepSkyObject.of("M92", DeepSkyType.GlobularCluster, 17.0, 17.1, 43.0, 8.0, 6.4),
        DeepSkyObject.of("M94", DeepSkyType.Galaxy, 12.0, 50.9, 41.0, 7.0, 8.2),
        DeepSkyObject.of("M97", DeepSkyType.PlanetaryNebula, 11.0, 14.8, 55.0, 1.0, 9.9),
        DeepSkyObject.of("M101", DeepSkyType.Galaxy, 14.0, 3.2, 54.0, 21.0, 7.9),
        DeepSkyObject.of("M104", DeepSkyType.Galaxy, 12.0, 40.0, -11.0, 37.0, 8.0),
        DeepSkyObject.of("M106", DeepSkyType.Galaxy, 12.0, 19.0, 47.0, 18.0, 8.4),
    )
}
