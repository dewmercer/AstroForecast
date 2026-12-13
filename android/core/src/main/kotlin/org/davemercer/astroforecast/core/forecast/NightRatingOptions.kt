package org.davemercer.astroforecast.core.forecast

import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.ZoneId

// Port of Forecast/NightRatingOptions.swift via NightRatingOptions.cs.

/**
 * A span of the night the user can observe in, in whole local hours of the place. 19 to 24 covers the hours starting
 * 19:00 to 23:00; an end at or before the start runs past midnight (22 to 2 covers 22:00 to 01:00), and an end equal
 * to the start covers the whole day. Hours are clamped: the start to 0–23, the end to 1–24 (24 is midnight).
 */
@Serializable(with = ObservationWindowSerializer::class)
class ObservationWindow(startHour: Int, endHour: Int) {
    val startHour: Int = startHour.coerceIn(0, 23)
    val endHour: Int = endHour.coerceIn(1, 24)

    /** How many hours the window covers, 1–24. */
    val length: Int get() = wrapped(endHour - startHour).let { if (it == 0) 24 else it }

    /** Whether the hour starting at [hour] (0–23) lies in the window. */
    fun contains(hour: Int): Boolean = wrapped(hour - startHour) < length

    override fun equals(other: Any?) = other is ObservationWindow && other.startHour == startHour && other.endHour == endHour
    override fun hashCode() = startHour * 31 + endHour
    override fun toString() = "ObservationWindow($startHour, $endHour)"

    private fun wrapped(hours: Int) = ((hours % 24) + 24) % 24
}

/** Stored as `{"startHour": 19, "endHour": 24}`, read through the clamping constructor. */
@Serializable
private class ObservationWindowSurrogate(val startHour: Int, val endHour: Int)

internal object ObservationWindowSerializer : kotlinx.serialization.KSerializer<ObservationWindow> {
    override val descriptor = ObservationWindowSurrogate.serializer().descriptor
    override fun serialize(encoder: kotlinx.serialization.encoding.Encoder, value: ObservationWindow) =
        encoder.encodeSerializableValue(ObservationWindowSurrogate.serializer(), ObservationWindowSurrogate(value.startHour, value.endHour))
    override fun deserialize(decoder: kotlinx.serialization.encoding.Decoder): ObservationWindow =
        decoder.decodeSerializableValue(ObservationWindowSurrogate.serializer()).let { ObservationWindow(it.startHour, it.endHour) }
}

/**
 * How the user observes, which decides the hours a night's scores are taken from.
 * @property windows the spans of the night to rate, at most [MAXIMUM_WINDOWS]; empty rates the whole night.
 * @property ignoreTwilight leave twilight hours out of the scores: the user observes only in full dark.
 * @property consecutiveHours the run of hours a night is scored by. 1 scores by the best window ([BestWindow.find]);
 * more scores by the best average over that many consecutive rated hours, and a window without such a run has no score.
 */
@Serializable
data class NightRatingOptions(
    val windows: List<ObservationWindow> = emptyList(),
    val ignoreTwilight: Boolean = false,
    val consecutiveHours: Int = 1,
) {
    /** A copy with the windows and hours kept in range. */
    fun normalized(): NightRatingOptions = copy(
        windows = windows.take(MAXIMUM_WINDOWS),
        consecutiveHours = consecutiveHours.coerceIn(MINIMUM_CONSECUTIVE_HOURS, MAXIMUM_CONSECUTIVE_HOURS),
    )

    /** Whether the hour starting at [time] lies in one of the windows (always, with none). */
    fun isInWindows(time: Double, zone: ZoneId): Boolean {
        if (windows.isEmpty()) return true
        val hour = hourOf(time, zone)
        return windows.any { it.contains(hour) }
    }

    /**
     * [items] split by window, in window order and keeping their own order; with no windows, all of them as one. An
     * item in two overlapping windows is in both.
     */
    fun <T> hoursByWindow(items: List<T>, time: (T) -> Double, zone: ZoneId): List<List<T>> {
        if (windows.isEmpty()) return listOf(items)
        val hours = items.map { hourOf(time(it), zone) }
        return windows.map { window -> items.filterIndexed { i, _ -> window.contains(hours[i]) } }
    }

    companion object {
        const val MAXIMUM_WINDOWS = 2
        const val MINIMUM_CONSECUTIVE_HOURS = 1
        const val MAXIMUM_CONSECUTIVE_HOURS = 8
        /** Deep sky is in twilight while the Sun is at or above this altitude (astronomical twilight). */
        const val DEEP_SKY_TWILIGHT_ALTITUDE = -18.0
        /** Planets are in twilight while the Sun is at or above this altitude (civil twilight). */
        const val PLANETARY_TWILIGHT_ALTITUDE = -6.0

        private fun hourOf(time: Double, zone: ZoneId): Int =
            Instant.ofEpochMilli(Math.round(time * 1000)).atZone(zone).hour
    }
}
