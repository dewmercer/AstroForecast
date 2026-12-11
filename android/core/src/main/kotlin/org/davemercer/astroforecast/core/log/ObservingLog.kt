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

/** One observing session: when and where, the night's forecast, how the sky really was, and notes. */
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

object ObservingLog {
    private val json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
        encodeDefaults = true
    }
    private val serializer = ListSerializer(LogEntry.serializer())

    fun encode(entries: List<LogEntry>): String = json.encodeToString(serializer, entries)

    /** Null when the text isn't a log. */
    fun decode(text: String): List<LogEntry>? = try {
        json.decodeFromString(serializer, text)
    } catch (e: SerializationException) {
        null
    } catch (e: IllegalArgumentException) {
        null
    }

    /** Every entry from both lists once: of two copies the later edit wins (on a tie, the first list's). Newest first. */
    fun merged(first: List<LogEntry>, second: List<LogEntry>): List<LogEntry> {
        val byId = LinkedHashMap<UUID, LogEntry>()
        for (entry in first + second) {
            val existing = byId[entry.id]
            if (existing == null || entry.modified > existing.modified) byId[entry.id] = entry
        }
        return sorted(byId.values)
    }

    /** Newest observation first; entries at the same time by id, so the order is stable. */
    fun sorted(entries: Collection<LogEntry>): List<LogEntry> =
        entries.sortedWith(compareByDescending<LogEntry> { it.date }.thenBy { it.id.toString().uppercase() })
}

enum class AccuracyKind { Planetary, DeepSky }

/**
 * How the forecast compared with what the observer saw, over the logged nights that have both: the planetary
 * score against the seeing they rated, the deep-sky score against the transparency.
 */
data class LogAccuracy(val kind: AccuracyKind, val count: Int, val exact: Int, val withinOne: Int, val bias: Double) {
    val runsHigh: Boolean get() = bias >= BIAS_THRESHOLD
    val runsLow: Boolean get() = bias <= -BIAS_THRESHOLD

    companion object {
        /** The mean difference beyond which the forecast is said to run high or low, in rating steps. */
        const val BIAS_THRESHOLD = 0.5

        /** Planetary first, then deep sky; a kind with no comparable nights is left out. */
        fun compute(entries: List<LogEntry>): List<LogAccuracy> = listOfNotNull(
            of(AccuracyKind.Planetary, entries.mapNotNull { e -> e.forecastPlanetary?.let { f -> e.seeing?.let { f.value - it.value } } }),
            of(AccuracyKind.DeepSky, entries.mapNotNull { e -> e.forecastDeepSky?.let { f -> e.transparency?.let { f.value - it.value } } }),
        )

        private fun of(kind: AccuracyKind, differences: List<Int>): LogAccuracy? = if (differences.isEmpty()) {
            null
        } else {
            LogAccuracy(kind, differences.size, differences.count { it == 0 }, differences.count { abs(it) <= 1 }, differences.average())
        }
    }
}
