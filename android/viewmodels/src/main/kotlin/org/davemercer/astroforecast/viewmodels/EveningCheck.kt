// android/viewmodels/src/main/kotlin/org/davemercer/astroforecast/viewmodels/EveningCheck.kt
//
// Purpose:
//   The evening check that builds the alert notifications, its scheduling, and the alert settings view
//   model.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.viewmodels

import kotlinx.coroutines.CancellationException
import org.davemercer.astroforecast.core.forecast.ForecastBuilder
import org.davemercer.astroforecast.core.forecast.NightForecast
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.notifications.NotificationDecider
import org.davemercer.astroforecast.core.notifications.NotificationDecision
import org.davemercer.astroforecast.core.notifications.NotificationRule
import org.davemercer.astroforecast.core.notifications.ScoreKind
import org.davemercer.astroforecast.core.openmeteo.ForecastResult
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoClient
import org.davemercer.astroforecast.core.seeing.ScoringOptions
import org.davemercer.astroforecast.core.widget.NightLink
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.UUID

// Port of Alert.cs: the evening check and its settings. Android runs the check from WorkManager at the alert time.

/**
 * A notification to show: its text, the night it opens, and the key it is recorded under.
 *
 * @property title The notification's title.
 * @property body The notification's text.
 * @property link The night the notification opens.
 * @property nightKey The once-only key recorded when it is shown.
 * @property isBestNight Whether it announces the week's best night rather than tonight.
 */
data class EveningAlert(val title: String, val body: String, val link: NightLink, val nightKey: String, val isBestNight: Boolean)

/**
 * The background evening check, as the iPhone's `BackgroundRefresh.check`: the alert's place (none chosen, or a
 * deleted one, = the current location), tonight, `NotificationDecider`, then one notification per night.
 *
 * @property client The forecast client.
 * @property store The app's saved state.
 * @property strings The text lookup.
 * @property display The phone's locale, clock and zone.
 * @property now The current time, Unix seconds.
 */
class EveningCheck(
    private val client: OpenMeteoClient,
    private val store: AppStore,
    private val strings: Strings,
    private val display: DisplayContext,
    private val now: () -> Double = { System.currentTimeMillis() / 1000.0 },
) {
    /**
     * Fetches (through the cache) and decides tonight's alert and, when the rule asks, the week's best night. Each
     * alert is shown first and recorded as sent only after, so one that never got shown is tried again next time.
     *
     * @param show Shows an alert (posts its notification).
     * @return The alerts shown; empty when none was due or the forecast couldn't be fetched.
     * @throws CancellationException The work was stopped; alerts shown before then are recorded.
     */
    suspend fun run(show: suspend (EveningAlert) -> Unit): List<EveningAlert> {
        val settings = store.settings.value
        val rule = settings.notificationRule
        if (!rule.enabled) return emptyList()
        val place = rule.placeId?.let { id -> store.saved.firstOrNull { it.id == id } } ?: store.current ?: return emptyList()

        val result: ForecastResult = try {
            client.forecast(place.coordinate, settings.weatherModel, false)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            return emptyList()
        }
        // A saved copy after a failed fetch isn't fresh enough to alert on (the iPhone skips too).
        if (result.servedFromCacheAfterError) return emptyList()
        // The settings changed while fetching: the next run uses the new ones.
        val latest = store.settings.value
        if (latest.notificationRule != rule || latest.ignoreMoonForDeepSky != settings.ignoreMoonForDeepSky ||
            latest.nightRating != settings.nightRating || latest.weatherModel != settings.weatherModel) {
            return emptyList()
        }

        val time = now()
        val nights = ForecastBuilder.build(result.bundle, place.coordinate, time, options = ScoringOptions(settings.ignoreMoonForDeepSky, place.bortle, settings.nightRating))
        if (nights.isEmpty()) return emptyList()
        val alerts = listOfNotNull(decide(nights[0], place, settings, time), decideBest(nights, place, settings, time))
        for (alert in alerts) {
            show(alert)
            store.recordSent(alert.nightKey)
        }
        return alerts
    }

    /**
     * The week's best night, when the rule asks for it and it beats tonight (see `NotificationDecider.bestNight`):
     * "Best night this week", "Sat 12 Dec · Deep sky: Excellent 22:00–04:00 · Home".
     *
     * @param nights The coming nights, tonight first.
     * @param place The alert's place.
     * @param settings The settings the alert follows.
     * @param now The current time, Unix seconds.
     * @return The alert, or null when none is due.
     */
    fun decideBest(nights: List<NightForecast>, place: Place, settings: AppSettings, now: Double): EveningAlert? {
        val decision = NotificationDecider.bestNight(nights, place.id, settings.notificationRule, store.sentNightKeys.toSet()) ?: return null
        if (decision.window.end <= now) return null
        val night = nights.first { it.window.eveningDate == decision.eveningDate }
        val text = Text(strings, display.locale)
        val formats = Formats(text, display, settings.clock)
        val body = formats.day(decision.eveningDate) + " · " + body(decision, night, place, settings, text, formats)
        return EveningAlert(text["Best night this week"], body, NightLink(place.id, decision.eveningDate), decision.nightKey, true)
    }

    /**
     * The alert for tonight, or null: below the threshold, already sent, too short a window, or one already
     * ended.
     *
     * @param tonight Tonight's forecast.
     * @param place The alert's place.
     * @param settings The settings the alert follows.
     * @param now The current time, Unix seconds.
     * @return The alert, or null.
     */
    fun decide(tonight: NightForecast, place: Place, settings: AppSettings, now: Double): EveningAlert? {
        val decision = NotificationDecider.decide(tonight, place.id, settings.notificationRule, store.sentNightKeys.toSet()) ?: return null
        // The work runs at or after the alert time (late when the phone dozed) and notifies at once: the window just
        // must not have ended.
        if (decision.window.end <= now) return null
        val text = Text(strings, display.locale)
        val formats = Formats(text, display, settings.clock)
        return EveningAlert(
            text["Observing forecast"], body(decision, tonight, place, settings, text, formats),
            NightLink(place.id, tonight.window.eveningDate), decision.nightKey, false,
        )
    }

    /**
     * "Planetary: Good 01:00–04:00 · Home", the times labelled when not in the phone's zone.
     *
     * @param decision The alert decided on.
     * @param tonight Tonight's forecast.
     * @param place The alert's place.
     * @param settings The settings the alert follows.
     * @param text The text lookup.
     * @param formats The number and time formatters.
     * @return The body.
     */
    private fun body(decision: NotificationDecision, tonight: NightForecast, place: Place, settings: AppSettings, text: Text, formats: Formats): String {
        val scores = ScoreText(text, formats)
        val zone = Formats.displayZone(tonight.window.timeZone, settings.timeDisplay)
        val start = Instant.ofEpochSecond(decision.window.start.toLong())
        var window = formats.range(decision.window, zone)
        if (zone.normalized() == ZoneOffset.UTC) {
            window += " UTC"
        } else if (zone.rules.getOffset(start) != display.deviceZone.rules.getOffset(start)) {
            window += " " + Formats.zoneLabel(zone, start)
        }
        val kind = scores.kindName(if (decision.kind == ScoreKind.DeepSky) NightScoreKind.DeepSky else NightScoreKind.Planetary)
        return text.t("%@: %@ %@ · %@", kind, scores.ratingLabel(decision.rating), window, place.name)
    }
}

/** How a new schedule treats a check that is already pending or running. */
enum class SchedulePolicy {
    /** Leave a pending or running check alone (app start): opening the app must not lose tonight's alert. */
    Keep,
    /** Replace it (the user turned the alert on or changed its time). */
    Replace,
    /** Queue the next check after the running one (the check scheduling tomorrow's run). */
    AfterCurrent,
}

/** Runs the evening check at a time (WorkManager in the app). */
interface AlertScheduler {
    /**
     * Schedules the next check at a time, replacing or keeping a pending one as [policy] says.
     * one.
     *
     * @param atEpochSeconds When to run, Unix seconds.
     * @param policy How a pending or running check is treated.
     */
    fun schedule(atEpochSeconds: Double, policy: SchedulePolicy)
    /** Cancels any scheduled check. */
    fun cancel()
}

/** When the evening check next runs. */
object AlertSchedule {
    /**
     * The next [NotificationRule.hour]:[NotificationRule.minute] on the phone's clock strictly after [now].
     *
     * @param rule The alert rule.
     * @param now The current time, Unix seconds.
     * @param zone The phone's zone.
     * @return The next run, Unix seconds.
     */
    fun nextRun(rule: NotificationRule, now: Double, zone: ZoneId): Double {
        val current = Instant.ofEpochMilli((now * 1000).toLong()).atZone(zone)
        var next = current.toLocalDate().atTime(rule.hour, rule.minute).atZone(zone)
        if (!next.isAfter(current)) next = current.toLocalDate().plusDays(1).atTime(rule.hour, rule.minute).atZone(zone)
        return next.toEpochSecond().toDouble()
    }
}

/**
 * The evening alert's settings: on/off, place, score, threshold, best night and time. Turning it on, or changing the
 * time, schedules the next run; turning it off cancels it.
 *
 * @property store The app's saved state.
 * @property scheduler Schedules and cancels the check.
 * @property strings The text lookup.
 * @property display The phone's locale, clock and zone.
 * @property now The current time, Unix seconds (replaceable in tests).
 */
class AlertSettingsViewModel(
    private val store: AppStore,
    private val scheduler: AlertScheduler,
    private val strings: Strings,
    private val display: DisplayContext,
    private val now: () -> Double = { System.currentTimeMillis() / 1000.0 },
) {
    /** The score wording, for the threshold choices. */
    private val scores = Text(strings, display.locale).let { ScoreText(it, Formats(it, display)) }

    /** Score choices: Planetary, Deep sky or Either. */
    val kindOptions: List<Option<ScoreKind>> = listOf(
        Option(scores.kindName(NightScoreKind.Planetary), ScoreKind.Planetary),
        Option(scores.kindName(NightScoreKind.DeepSky), ScoreKind.DeepSky),
        Option(strings["Either"], ScoreKind.Either),
    )

    /** Threshold choices: Excellent to Bad. */
    val thresholdOptions: List<Option<Rating>> =
        listOf(Rating.Excellent, Rating.Good, Rating.Fair, Rating.Poor, Rating.Bad).map { Option(scores.ratingLabel(it), it) }

    /** "Current location" (null), then the saved places. */
    val placeOptions: List<Option<UUID>>
        get() = listOf(Option<UUID>(strings["Current location"], null)) + store.saved.map { Option(it.name, it.id) }

    /** The alert's rule. */
    private val rule get() = store.settings.value.notificationRule

    /** Whether the alert is on. */
    var enabled: Boolean
        get() = rule.enabled
        set(value) = change(reschedule = true) { it.copy(enabled = value) }

    /** The alert's place, or null for the current location. */
    var placeId: UUID?
        get() = rule.placeId
        set(value) = change(reschedule = false) { it.copy(placeId = value) }

    /** Which score the alert watches. */
    var scoreKind: ScoreKind
        get() = rule.scoreKind
        set(value) = change(reschedule = false) { it.copy(scoreKind = value) }

    /** The lowest rating worth an alert. */
    var threshold: Rating
        get() = rule.threshold
        set(value) = change(reschedule = false) { it.copy(threshold = value) }

    /** Also announce the coming week's best night. */
    var bestNightOfWeek: Boolean
        get() = rule.bestNightOfWeek
        set(value) = change(reschedule = false) { it.copy(bestNightOfWeek = value) }

    /** The alert's hour, 0–23. */
    val hour: Int get() = rule.hour
    /** The alert's minute, 0–59. */
    val minute: Int get() = rule.minute

    /**
     * Sets the alert time, clamped to a valid hour and minute, and reschedules the check.
     *
     * @param hour The hour, 0–23.
     * @param minute The minute, 0–59.
     */
    fun setTime(hour: Int, minute: Int) = change(reschedule = true) { it.copy(hour = hour.coerceIn(0, 23), minute = minute.coerceIn(0, 59)) }

    /**
     * Makes the schedule match the settings: at startup ([SchedulePolicy.Keep]) and after each run.
     *
     * @param policy How a pending check is treated; kept by default.
     */
    fun sync(policy: SchedulePolicy = SchedulePolicy.Keep) {
        val rule = rule
        if (rule.enabled) scheduler.schedule(AlertSchedule.nextRun(rule, now(), display.deviceZone), policy) else scheduler.cancel()
    }

    /**
     * Changes the rule and saves it, then syncs the scheduled check when needed.
     *
     * @param reschedule Whether the scheduled check must follow the change (on/off or time).
     * @param change The edit.
     */
    private fun change(reschedule: Boolean, change: (NotificationRule) -> NotificationRule) {
        val before = rule
        store.updateSettings { it.copy(notificationRule = change(it.notificationRule)) }
        if (reschedule && rule != before) sync(SchedulePolicy.Replace)
    }
}
