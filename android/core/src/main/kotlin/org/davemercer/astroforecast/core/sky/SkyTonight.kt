package org.davemercer.astroforecast.core.sky

import org.davemercer.astroforecast.core.astronomy.AstroMath
import org.davemercer.astroforecast.core.astronomy.Darkness
import org.davemercer.astroforecast.core.astronomy.Lunar
import org.davemercer.astroforecast.core.astronomy.NightWindow
import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Interval
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

// Port of Sky/SkyTonight.swift via SkyTonight.cs. Times are Unix seconds.

data class PlanetVisibility(val planet: Planet, val visible: Interval, val highestAltitude: Double, val highestAt: Double)

/** A deep-sky object that climbs well up during a night's dark hours. */
data class DeepSkyVisibility(val obj: DeepSkyObject, val highestAltitude: Double, val highestAt: Double)

/** What's up on a night: planets, deep-sky objects, meteor showers and a lunar eclipse. */
data class SkyTonight(
    val planets: List<PlanetVisibility>,
    val showers: List<ActiveShower>,
    val lunarEclipse: LunarEclipse?,
    /** The brightest catalogue objects well up while it is dark, in the order they are highest. */
    val deepSky: List<DeepSkyVisibility> = emptyList(),
) {
    companion object {
        /** Lower than this, a planet is lost in murk and buildings. */
        const val MINIMUM_ALTITUDE = 10.0
        /** Faint, extended objects need more height. */
        const val DEEP_SKY_MINIMUM_ALTITUDE = 30.0
        /** How many deep-sky objects a night lists at most: the brightest. */
        const val DEEP_SKY_LIMIT = 10

        fun compute(window: NightWindow, coordinate: Coordinate): SkyTonight = SkyTonight(
            planetsUp(window, coordinate),
            MeteorShowers.active(window.eveningDate).filter { 90 - abs(coordinate.latitude - it.shower.radiantDeclination) >= 20 },
            eclipse(window, coordinate),
            deepSkyUp(window, coordinate),
        )

        private fun samples(span: Interval): List<Double> {
            val result = mutableListOf<Double>()
            var offset = 0.0
            while (offset <= span.duration) {
                result.add(span.start + offset)
                offset += 600
            }
            result.add(span.end)
            return result
        }

        private fun deepSkyUp(window: NightWindow, coordinate: Coordinate): List<DeepSkyVisibility> {
            if (window.darkness == Darkness.None) return emptyList()
            val span = darkSpan(window) ?: return emptyList()
            val times = samples(span)
            val visible = mutableListOf<DeepSkyVisibility>()
            for (obj in DeepSkyCatalog.OBJECTS) {
                // maxBy keeps the first of equal maxima, as LINQ's MaxBy.
                val highest = times.map { it to AstroMath.horizontal(obj.position, it, coordinate) }.maxBy { it.second }
                if (highest.second >= DEEP_SKY_MINIMUM_ALTITUDE) visible.add(DeepSkyVisibility(obj, highest.second, highest.first))
            }
            return visible.sortedBy { it.obj.magnitude }.take(DEEP_SKY_LIMIT)
                .sortedWith(compareBy<DeepSkyVisibility> { it.highestAt }.thenBy { it.obj.id })
        }

        private fun darkSpan(window: NightWindow): Interval? {
            val dark = window.darkInterval
            if (dark != null && window.darkness != Darkness.None) return dark
            if (window.darkHours.size < 2) return null
            return Interval(window.darkHours.first(), window.darkHours.last())
        }

        private fun planetsUp(window: NightWindow, coordinate: Coordinate): List<PlanetVisibility> {
            val span = darkSpan(window) ?: return emptyList()
            val times = samples(span)
            val result = mutableListOf<PlanetVisibility>()
            for (planet in Planet.entries) {
                val altitudes = times.map { it to Planets.altitude(planet, it, coordinate) }
                val up = altitudes.filter { it.second >= MINIMUM_ALTITUDE }
                if (up.isEmpty()) continue
                val highest = altitudes.maxBy { it.second }
                result.add(PlanetVisibility(planet, Interval(up.first().first, up.last().first), highest.second, highest.first))
            }
            return result.sortedBy { it.highestAt }
        }

        private fun eclipse(window: NightWindow, coordinate: Coordinate): LunarEclipse? {
            for (eclipse in LunarEclipses.inRange(window.start - 6 * 3600, window.end + 6 * 3600)) {
                val start = max(eclipse.partialStart, window.start)
                val end = min(eclipse.partialEnd, window.end)
                if (start > end) continue
                var t = start
                while (t <= end) {
                    if (Lunar.altitude(t, coordinate) > 0) return eclipse
                    t += 300
                }
            }
            return null
        }
    }
}

/** Port of Sky/SkyCache.swift: each night's "What's up" for a place, computed once; keeps the most recent nights. */
class SkyCache(capacity: Int = 32, private val compute: (NightWindow, Coordinate) -> SkyTonight = SkyTonight::compute) {
    private val capacity = max(1, capacity)
    private val entries = LinkedHashMap<List<Double>, SkyTonight>()

    fun sky(window: NightWindow, coordinate: Coordinate): SkyTonight {
        val key = listOf(window.start, window.end, coordinate.latitude, coordinate.longitude)
        synchronized(entries) { entries[key]?.let { return it } }
        val sky = compute(window, coordinate)
        synchronized(entries) {
            if (key !in entries) {
                entries[key] = sky
                while (entries.size > capacity) entries.remove(entries.keys.first())
            }
        }
        return sky
    }

    companion object {
        val shared = SkyCache()
    }
}
