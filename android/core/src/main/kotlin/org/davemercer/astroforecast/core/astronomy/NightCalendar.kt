package org.davemercer.astroforecast.core.astronomy

import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Interval
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.roundToLong

// Port of Astronomy/NightCalendar.swift via NightCalendar.cs, with java.time in place of NodaTime.

/** How dark a night gets. */
enum class Darkness {
    /** The Sun goes below −18°. */
    Astronomical,
    /** The Sun goes below −12° but not −18°. */
    Nautical,
    /** The Sun never goes below −12°. */
    None,
}

/** A noon-to-noon block in the place's time zone, named after its evening. */
data class NightWindow(
    val eveningDate: LocalDate,
    val start: Double,
    val end: Double,
    val timeZone: ZoneId,
    val darkness: Darkness,
    val darkInterval: Interval?,
    val darkHours: List<Double>,
)

/** Unix seconds ⇄ java.time, to the microsecond (as NodaTime ticks were in C#, finer than any value the Kit produces). */
object UnixTime {
    fun toInstant(unixSeconds: Double): Instant {
        val micros = (unixSeconds * 1_000_000).roundToLong()
        return Instant.ofEpochSecond(Math.floorDiv(micros, 1_000_000L), Math.floorMod(micros, 1_000_000L) * 1000)
    }

    fun toUnix(zoned: ZonedDateTime): Double = toUnix(zoned.toInstant())

    fun toUnix(instant: Instant): Double = instant.epochSecond + instant.nano / 1e9

    fun zoned(unixSeconds: Double, zone: ZoneId): ZonedDateTime = toInstant(unixSeconds).atZone(zone)

    /** Whole seconds, for times that are already integral. */
    fun floorSeconds(unixSeconds: Double): Long = floor(unixSeconds).toLong()
}

object NightCalendar {
    private const val ASTRONOMICAL_THRESHOLD = -18.0
    private const val NAUTICAL_THRESHOLD = -12.0
    private const val SAMPLE_STEP = 600.0
    private const val CROSSING_PRECISION = 60.0

    /** [count] consecutive nights, the first being the noon-to-noon block containing [now]. */
    fun nights(now: Double, count: Int, timeZone: ZoneId, coordinate: Coordinate): List<NightWindow> {
        val firstNoon = noonStartingBlock(now, timeZone)
        // atZone resolves a gap by moving forward and an overlap to the earlier offset, as NodaTime's InZoneLeniently.
        val boundaries = (0..max(count, 0)).map { day -> UnixTime.toUnix(firstNoon.plusDays(day.toLong()).atZone(timeZone)) }
        return (1 until boundaries.size).map { i -> night(boundaries[i - 1], boundaries[i], timeZone, coordinate) }
    }

    /** Local noon of the day [now] falls in, or of the previous day if [now] is before noon. */
    private fun noonStartingBlock(now: Double, timeZone: ZoneId): LocalDateTime {
        val local = UnixTime.zoned(now, timeZone).toLocalDateTime()
        val noon = local.toLocalDate().atTime(LocalTime.NOON)
        return if (now < UnixTime.toUnix(noon.atZone(timeZone))) noon.minusDays(1) else noon
    }

    private fun night(start: Double, end: Double, timeZone: ZoneId, coordinate: Coordinate): NightWindow {
        fun altitude(time: Double) = Solar.altitude(time, coordinate)
        val samples = mutableListOf<Pair<Double, Double>>()
        var t = start
        while (t < end) {
            samples.add(t to altitude(t))
            t += SAMPLE_STEP
        }
        val lowest = samples.minOfOrNull { it.second } ?: 0.0

        val (darkness, threshold) = when {
            lowest < ASTRONOMICAL_THRESHOLD -> Darkness.Astronomical to ASTRONOMICAL_THRESHOLD
            lowest < NAUTICAL_THRESHOLD -> Darkness.Nautical to NAUTICAL_THRESHOLD
            else -> Darkness.None to null
        }

        val darkHours = mutableListOf<Double>()
        t = start
        while (t < end) {
            if (altitude(t) < 0) darkHours.add(t)
            t += 3600
        }

        return NightWindow(
            UnixTime.zoned(start, timeZone).toLocalDate(),
            start,
            end,
            timeZone,
            darkness,
            threshold?.let { darkInterval(it, samples, end, ::altitude) },
            darkHours,
        )
    }

    /**
     * From the first to the last sample below [threshold], each edge refined by bisection; an edge stays at
     * the window boundary when the Sun is already below the threshold there.
     */
    private fun darkInterval(
        threshold: Double,
        samples: List<Pair<Double, Double>>,
        end: Double,
        altitude: (Double) -> Double,
    ): Interval? {
        val first = samples.indexOfFirst { it.second < threshold }
        val last = samples.indexOfLast { it.second < threshold }
        if (first < 0 || last < 0) return null
        val isDark = { time: Double -> altitude(time) < threshold }

        val darkStart = if (first == 0) samples[0].first else crossing(samples[first - 1].first, samples[first].first, isDark)
        val darkEnd = if (last == samples.size - 1) end else crossing(samples[last + 1].first, samples[last].first, isDark)
        return Interval(darkStart, darkEnd)
    }

    /** Bisects until within [CROSSING_PRECISION], returning the dark side. */
    private fun crossing(light: Double, dark: Double, isDark: (Double) -> Boolean): Double {
        var l = light
        var d = dark
        while (abs(d - l) > CROSSING_PRECISION) {
            val middle = (l + d) / 2
            if (isDark(middle)) d = middle else l = middle
        }
        return d
    }
}
