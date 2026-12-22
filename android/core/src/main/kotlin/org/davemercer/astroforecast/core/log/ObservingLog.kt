// android/core/src/main/kotlin/org/davemercer/astroforecast/core/log/ObservingLog.kt
//
// Purpose:
//   The observing log's entries, storage format, merge rule and forecast accuracy summary.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.log

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.models.UUIDSerializer
import java.util.UUID
import kotlin.math.abs

// Port of Log/ObservingLog.swift and Log/LogAccuracy.swift: the Kit's JSON (dates in seconds since 1970), so a
// log can move between the platforms. Android keeps its log on the phone only.

/**
 * One observing session: when and where, the night's forecast, how the sky really was, and notes.
 *
 * @property id The entry's id, stable across devices.
 * @property date When the session took place.
 * @property placeName The place's name when the entry was made.
 * @property modified The last edit; the later edit wins when copies of an entry meet.
 * @property placeId The place's id, or null when it wasn't a saved place.
 * @property forecastPlanetary The forecast for that night when the entry was made, to compare with what was
 *     seen.
 * @property forecastDeepSky The deep-sky forecast for that night, or null.
 * @property seeing The observer's own ratings of the night.
 * @property transparency The observer's transparency rating, or null.
 * @property targets What was observed.
 * @property notes Free-form notes.
 */
@Serializable
data class LogEntry(
    @Serializable(with = UUIDSerializer::class) val id: UUID,
    /** When the session took place, Unix seconds. */
    val date: Double,
    val placeName: String,
    val modified: Double,
    @SerialName("placeID") @Serializable(with = UUIDSerializer::class) val placeId: UUID? = null,
    val forecastPlanetary: Rating? = null,
    val forecastDeepSky: Rating? = null,
    val seeing: Rating? = null,
    val transparency: Rating? = null,
    val targets: String = "",
    val notes: String = "",
)

/**
 * The log's storage format and merge rule, shared by local files and iCloud sync. Each entry syncs under its own
 * key ("log.<id>"), as JSON with dates in seconds since 1970; a deleted entry's key holds its tombstone.
 */
object ObservingLog {
    /** The JSON format: unknown keys ignored, nulls left out, defaults written. */
    private val json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
        encodeDefaults = true
    }
    /** Encodes and decodes a list of entries. */
    private val serializer = ListSerializer(LogEntry.serializer())

    /**
     * Encodes entries as a JSON array.
     *
     * @param entries The entries.
     * @return Their JSON array.
     */
    fun encode(entries: List<LogEntry>): String = json.encodeToString(serializer, entries)

    /**
     * Null when the text isn't a log.
     *
     * @param text The JSON text.
     * @return The entries, or null if the text isn't a log.
     */
    fun decode(text: String): List<LogEntry>? = try {
        json.decodeFromString(serializer, text)
    } catch (e: SerializationException) {
        null
    } catch (e: IllegalArgumentException) {
        null
    }

    /**
     * Every entry from both lists once: of two copies the later edit wins (on a tie, the first list's). Newest
     * first.
     *
     * @param first One list.
     * @param second The other.
     * @return The merged entries.
     */
    fun merged(first: List<LogEntry>, second: List<LogEntry>): List<LogEntry> {
        val byId = LinkedHashMap<UUID, LogEntry>()
        for (entry in first + second) {
            val existing = byId[entry.id]
            if (existing == null || entry.modified > existing.modified) byId[entry.id] = entry
        }
        return sorted(byId.values)
    }

    /**
     * Newest observation first; entries at the same time by id, so the order is stable.
     *
     * @param entries The entries.
     * @return Them sorted.
     */
    fun sorted(entries: Collection<LogEntry>): List<LogEntry> =
        entries.sortedWith(compareByDescending<LogEntry> { it.date }.thenBy { it.id.toString().uppercase() })
}

/** Which forecast score a logged session is compared with. */
enum class AccuracyKind {
    /** The planetary score. */
    Planetary,
    /** The deep-sky score. */
    DeepSky,
}

/**
 * How the forecast compared with what the observer saw, over the logged nights that have both: the planetary
 * score against the seeing they rated, the deep-sky score against the transparency.
 *
 * @property kind Which score is compared.
 * @property count Nights compared.
 * @property exact Nights the forecast matched exactly.
 * @property withinOne Nights the forecast was at most one step off.
 * @property bias The mean of forecast minus seen, in rating steps: positive when the forecast promised more.
 */
data class LogAccuracy(val kind: AccuracyKind, val count: Int, val exact: Int, val withinOne: Int, val bias: Double) {
    /** The forecast tends to promise more than was seen. */
    val runsHigh: Boolean get() = bias >= BIAS_THRESHOLD
    /** The forecast tends to promise less than was seen. */
    val runsLow: Boolean get() = bias <= -BIAS_THRESHOLD

    companion object {
        /** The mean difference beyond which the forecast is said to run high or low, in rating steps. */
        const val BIAS_THRESHOLD = 0.5

        /**
         * Planetary first, then deep sky; a kind with no comparable nights is left out.
         *
         * @param entries The log entries.
         * @return Up to two summaries.
         */
        fun compute(entries: List<LogEntry>): List<LogAccuracy> = listOfNotNull(
            of(AccuracyKind.Planetary, entries.mapNotNull { e -> e.forecastPlanetary?.let { f -> e.seeing?.let { f.value - it.value } } }),
            of(AccuracyKind.DeepSky, entries.mapNotNull { e -> e.forecastDeepSky?.let { f -> e.transparency?.let { f.value - it.value } } }),
        )

        /**
         * The accuracy of one score over the logged sessions.
         *
         * @param kind Which score.
         * @param differences Each session's forecast rating minus the observed one.
         * @return The accuracy, or null when no session has both ratings.
         */
        private fun of(kind: AccuracyKind, differences: List<Int>): LogAccuracy? = if (differences.isEmpty()) {
            null
        } else {
            LogAccuracy(kind, differences.size, differences.count { it == 0 }, differences.count { abs(it) <= 1 }, differences.average())
        }
    }
}
