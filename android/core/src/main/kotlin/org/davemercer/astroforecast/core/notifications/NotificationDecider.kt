package org.davemercer.astroforecast.core.notifications

import kotlinx.serialization.EncodeDefault
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.davemercer.astroforecast.core.forecast.Confidence
import org.davemercer.astroforecast.core.forecast.NightForecast
import org.davemercer.astroforecast.core.forecast.NightScore
import org.davemercer.astroforecast.core.models.Interval
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.models.UUIDSerializer
import java.time.LocalDate
import java.util.Locale
import java.util.UUID

// Port of Notifications/NotificationDecider.swift via NotificationDecider.cs.

@Serializable
enum class ScoreKind {
    @SerialName("planetary") Planetary,
    @SerialName("deepSky") DeepSky,
    @SerialName("either") Either,
}

/**
 * The evening alert's settings, in the Kit's JSON shape. A null [placeId] means the current location.
 * [bestNightOfWeek] also announces the coming week's best night when it beats tonight (off in rules saved before it existed).
 */
@OptIn(ExperimentalSerializationApi::class)
@Serializable
data class NotificationRule(
    @EncodeDefault val enabled: Boolean = false,
    @SerialName("placeID") @Serializable(with = UUIDSerializer::class) val placeId: UUID? = null,
    @EncodeDefault val scoreKind: ScoreKind = ScoreKind.Either,
    @EncodeDefault val threshold: Rating = Rating.Good,
    @EncodeDefault val hour: Int = 16,
    @EncodeDefault val minute: Int = 0,
    @EncodeDefault val bestNightOfWeek: Boolean = false,
)

/** [kind] is Planetary or DeepSky, never Either. [eveningDate] is the night's, in the place's zone. */
data class NotificationDecision(val kind: ScoreKind, val rating: Rating, val window: Interval, val nightKey: String, val eveningDate: LocalDate)

object NotificationDecider {
    private const val MINIMUM_WINDOW_DURATION = 7200.0

    /** The key that stops a second alert for the same place and night: "<UUID>-YYYY-MM-DD", the UUID upper case as Swift prints it. */
    fun nightKey(placeId: UUID, night: NightForecast): String =
        placeId.toString().uppercase(Locale.ROOT) + "-" + night.window.eveningDate.toString()

    fun decide(tonight: NightForecast, placeId: UUID, rule: NotificationRule, alreadySent: Set<String>): NotificationDecision? {
        if (!rule.enabled) return null
        val key = nightKey(placeId, tonight)
        if (key in alreadySent) return null
        return candidate(tonight, rule, key)
    }

    /**
     * The coming week's best night for the rule, when the rule asks for it: the night after tonight with the highest
     * qualifying rating (the earliest on a tie), if that beats tonight. Low-confidence nights are not announced. Each
     * is announced once: its key is "best-" + [nightKey].
     */
    fun bestNight(nights: List<NightForecast>, placeId: UUID, rule: NotificationRule, alreadySent: Set<String>): NotificationDecision? {
        if (!rule.enabled || !rule.bestNightOfWeek || nights.isEmpty()) return null
        val tonightRating = candidate(nights[0], rule, "")?.rating
        var best: NotificationDecision? = null
        for (night in nights.drop(1)) {
            val decision = candidate(night, rule, "best-" + nightKey(placeId, night), confidentOnly = true) ?: continue
            if (best == null || decision.rating > best.rating) best = decision
        }
        val found = best ?: return null
        if ((tonightRating != null && found.rating <= tonightRating) || found.nightKey in alreadySent) return null
        return found
    }

    /** The night's better qualifying score for the rule: at or above the threshold with a window of two hours. */
    private fun candidate(night: NightForecast, rule: NotificationRule, nightKey: String, confidentOnly: Boolean = false): NotificationDecision? {
        fun candidate(kind: ScoreKind, score: NightScore, confidence: Confidence): NotificationDecision? {
            val window = score.window
            return if (score.rating >= rule.threshold && !(confidentOnly && confidence == Confidence.Low) &&
                window != null && window.duration >= MINIMUM_WINDOW_DURATION
            ) {
                NotificationDecision(kind, score.rating, window, nightKey, night.window.eveningDate)
            } else {
                null
            }
        }

        val planetary = candidate(ScoreKind.Planetary, night.planetary, night.seeingConfidence)
        val deepSky = candidate(ScoreKind.DeepSky, night.deepSky, night.confidence)
        return when (rule.scoreKind) {
            ScoreKind.Planetary -> planetary
            ScoreKind.DeepSky -> deepSky
            ScoreKind.Either -> when {
                planetary == null -> deepSky
                deepSky == null -> planetary
                deepSky.rating > planetary.rating -> deepSky
                else -> planetary
            }
        }
    }
}
