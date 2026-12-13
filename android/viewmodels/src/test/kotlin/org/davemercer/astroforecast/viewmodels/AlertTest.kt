// android/viewmodels/src/test/kotlin/org/davemercer/astroforecast/viewmodels/AlertTest.kt
//
// Purpose:
//   Tests for the evening check and the alert settings.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.viewmodels

import kotlinx.coroutines.runBlocking
import org.davemercer.astroforecast.core.astronomy.Darkness
import org.davemercer.astroforecast.core.astronomy.MoonNight
import org.davemercer.astroforecast.core.astronomy.NightWindow
import org.davemercer.astroforecast.core.forecast.Confidence
import org.davemercer.astroforecast.core.forecast.ForecastBuilder
import org.davemercer.astroforecast.core.forecast.NightForecast
import org.davemercer.astroforecast.core.forecast.NightScore
import org.davemercer.astroforecast.core.models.Interval
import org.davemercer.astroforecast.core.models.Rating
import org.davemercer.astroforecast.core.notifications.NotificationDecider
import org.davemercer.astroforecast.core.notifications.NotificationRule
import org.davemercer.astroforecast.core.notifications.ScoreKind
import org.davemercer.astroforecast.core.openmeteo.ForecastCache
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoClient
import org.davemercer.astroforecast.core.seeing.LimitingFactor
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource
import java.io.File
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.Locale

/** An alert scheduler that records what it is asked to do. */
class FakeScheduler : AlertScheduler {
    /** The last scheduled run, Unix seconds, or null. */
    var scheduledAt: Double? = null
    /** How many times the check was cancelled. */
    var cancels = 0
    /** The last schedule's policy, or null. */
    var policy: SchedulePolicy? = null
    /**
     * Records the run and its policy.
     * one.
     *
     * @param atEpochSeconds When to run, Unix seconds.
     * @param policy How a pending check is treated.
     */
    override fun schedule(atEpochSeconds: Double, policy: SchedulePolicy) {
        scheduledAt = atEpochSeconds
        this.policy = policy
    }
    /** Counts the cancel. */
    override fun cancel() {
        scheduledAt = null
        cancels++
    }
}

/**
 * An evening check over the London fixture with an enabled alert, recording each alert shown.
 *
 * @param threshold The lowest rating worth an alert; Bad by default.
 * @param kind Which score; either by default.
 * @param hour The alert hour; 16 by default.
 * @param deviceOffsetHours The phone's UTC offset, hours; 0 by default.
 */
class AlertHarness(threshold: Rating = Rating.Bad, kind: ScoreKind = ScoreKind.Either, hour: Int = 16, deviceOffsetHours: Int = 0) {
    /** The view model test harness. */
    val h = Harness()
    /** The check under test. */
    val check: EveningCheck

    init {
        h.store.updateSettings { it.copy(notificationRule = NotificationRule(true, Harness.london.id, kind, threshold, hour)) }
        val display = DisplayContext(Locale.UK, true, ZoneOffset.ofHours(deviceOffsetHours))
        check = EveningCheck(h.client, h.store, SourceStrings, display) { h.now }
    }

    /**
     * Runs the check, showing nothing.
     *
     * @return The alerts shown.
     */
    fun run(): List<EveningAlert> = runBlocking { check.run { } }

    /**
     * Tonight as the check sees it.
     *
     * @return London's first night from the cache.
     */
    fun tonight(): NightForecast {
        val bundle = ForecastCache(File(h.directory, "cache")).load(Harness.london.coordinate)!!
        return ForecastBuilder.build(bundle, Harness.london.coordinate, h.now)[0]
    }
}

// Ported from AlertTests.cs and NewFeatureTests.cs.
/** Tests for the evening check and the alert settings. */
class AlertTest {
    /** Test: Notifies With The Mac Wording. */
    @Test
    fun notifiesWithTheMacWording() {
        val a = AlertHarness()
        val alert = a.run().single()
        assertEquals("Observing forecast", alert.title)
        assertTrue(Regex("""^(Planetary|Deep sky): (Bad|Poor|Fair|Good|Excellent) \d\d:\d\d–\d\d:\d\d · London$""").matches(alert.body), alert.body)
        assertEquals(Harness.london.id, alert.link.placeId)
        assertEquals(a.tonight().window.eveningDate, alert.link.date)
        assertFalse(alert.isBestNight)
    }

    /** Test: Alerts Once Per Night. */
    @Test
    fun alertsOncePerNight() {
        val a = AlertHarness()
        val first = a.run()
        assertEquals(1, first.size)
        assertTrue(a.run().isEmpty())
        assertTrue(first[0].nightKey in a.h.store.sentNightKeys)
    }

    /** Test: An alert that couldn't be shown isn't recorded, so the next run tries it again. */
    @Test
    fun recordsOnlyAlertsThatWereShown() {
        val a = AlertHarness()
        val failure = runCatching { runBlocking { a.check.run { throw IllegalStateException("no notification") } } }
        assertTrue(failure.isFailure)
        assertTrue(a.h.store.sentNightKeys.isEmpty())
        assertEquals(1, a.run().size)
    }

    /** Test: Late Run Still Alerts While Window Open. */
    @Test
    fun lateRunStillAlertsWhileWindowOpen() {
        val a = AlertHarness()
        a.run() // fills the cache
        val decision = NotificationDecider.decide(a.tonight(), Harness.london.id, a.h.store.settings.value.notificationRule, emptySet())!!
        a.h.store.clearSentNightKeys()
        // The phone was asleep at 16:00 and the work ran late, before the window has ended: it notifies.
        a.h.now = decision.window.start - 60
        assertTrue(a.h.now > FixtureFetcher.firstHour + 16 * 3600)
        assertEquals(1, a.run().size)
    }

    /** Test: Late Run After Window Ends Is Silent. */
    @Test
    fun lateRunAfterWindowEndsIsSilent() {
        val a = AlertHarness()
        a.run()
        val decision = NotificationDecider.decide(a.tonight(), Harness.london.id, a.h.store.settings.value.notificationRule, emptySet())!!
        a.h.store.clearSentNightKeys()
        a.h.now = decision.window.end + 60
        assertTrue(a.run().none { it.nightKey == decision.nightKey })
    }

    /**
     * Test: Alerts At The Set Time Whatever The Phone Zone.
     *
     * @param offset The phone's UTC offset, hours.
     * @param hour The alert hour.
     */
    @ParameterizedTest
    @CsvSource("-10,23", "-8,21", "9,16")
    fun alertsAtTheSetTimeWhateverThePhoneZone(offset: Int, hour: Int) {
        val a = AlertHarness(hour = hour, deviceOffsetHours = offset)
        a.h.now = FixtureFetcher.firstHour + 86400 + (hour - offset) * 3600
        val probe = OpenMeteoClient(a.h.fetcher, ForecastCache(File(a.h.directory, "probe"))) { a.h.now }
        val bundle = runBlocking { probe.forecast(Harness.london.coordinate) }.bundle
        val tonight = ForecastBuilder.build(bundle, Harness.london.coordinate, a.h.now)[0]
        assertNotNull(NotificationDecider.decide(tonight, Harness.london.id, a.h.store.settings.value.notificationRule, emptySet()))
        assertEquals(1, a.run().size)
    }

    /** Test: Labels Times In Another Zone By Offset. */
    @Test
    fun labelsTimesInAnotherZoneByOffset() {
        assertFalse("GMT" in AlertHarness().run().single().body)
        val tokyo = AlertHarness(deviceOffsetHours = 9).run().single().body
        assertTrue(tokyo.endsWith(" GMT · London"), tokyo)
        assertFalse("Europe/" in tokyo)
    }

    /** Test: Below Threshold No Notification. */
    @Test
    fun belowThresholdNoNotification() {
        val probe = AlertHarness()
        probe.run()
        val tonight = probe.tonight()
        val best = maxOf(tonight.planetary.rating, tonight.deepSky.rating)
        assertTrue(best < Rating.Excellent)
        val a = AlertHarness(threshold = best.shifted(1))
        assertTrue(a.run().isEmpty())
        assertTrue(a.h.store.sentNightKeys.isEmpty())
    }

    /** Test: Skips When Offline Or Disabled. */
    @Test
    fun skipsWhenOfflineOrDisabled() {
        val a = AlertHarness()
        a.h.fetcher.offline = true
        assertTrue(a.run().isEmpty())
        val b = AlertHarness()
        b.h.store.updateSettings { it.copy(notificationRule = it.notificationRule.copy(enabled = false)) }
        assertTrue(b.run().isEmpty())
        assertEquals(0, b.h.fetcher.calls)
    }

    /** Review Focus 2: a saved copy after a failed fetch is never alerted on, however good it looks. */
    @Test
    fun staleCacheNeverAlerts() {
        val a = AlertHarness()
        a.run()
        a.h.store.clearSentNightKeys()
        a.h.now += 2 * 3600
        a.h.fetcher.offline = true
        assertTrue(a.run().isEmpty())
        assertTrue(a.h.store.sentNightKeys.isEmpty())
    }

    /** Test: Uses The Current Location When No Place Is Chosen. */
    @Test
    fun usesTheCurrentLocationWhenNoPlaceIsChosen() {
        val a = AlertHarness()
        a.h.store.deletePlace(Harness.london.id)
        a.h.store.updateCurrentLocation(Harness.london.coordinate, "Current location")
        a.h.store.updateSettings { it.copy(notificationRule = it.notificationRule.copy(placeId = null)) }
        val alert = a.run().single()
        assertTrue(alert.body.endsWith(" · Current location"))
        assertEquals(a.h.store.current!!.id, alert.link.placeId)
    }

    /** Review Focus 5: a rule still naming a deleted place falls back to the current location. */
    @Test
    fun deletedRulePlaceFallsBackToCurrentLocation() {
        val a = AlertHarness()
        a.h.store.deletePlace(Harness.london.id)
        a.h.store.updateCurrentLocation(Harness.london.coordinate, "Current location")
        assertEquals(Harness.london.id, a.h.store.settings.value.notificationRule.placeId)
        val alert = a.run().single()
        assertEquals(a.h.store.current!!.id, alert.link.placeId)
        // No current location either: nothing to check, and no crash.
        a.h.store.clearCurrentLocation()
        a.h.store.clearSentNightKeys()
        assertTrue(a.run().isEmpty())
    }

    /**
     * A UTC date and time as Unix seconds.
     *
     * @param year The year.
     * @param month The month.
     * @param day The day of the month.
     * @param hour The hour; 0 by default.
     * @return Unix seconds.
     */
    private fun utc(year: Int, month: Int, day: Int, hour: Int = 0) = LocalDateTime.of(year, month, day, hour, 0).toEpochSecond(ZoneOffset.UTC).toDouble()

    /**
     * A night with a deep-sky score and a 3-hour window.
     *
     * @param evening The night's evening date.
     * @param deepSky The deep-sky rating.
     * @param windowStart The window's start, Unix seconds.
     * @return The night.
     */
    private fun night(evening: LocalDate, deepSky: Rating, windowStart: Double): NightForecast {
        val start = evening.atStartOfDay().toEpochSecond(ZoneOffset.UTC) + 12 * 3600.0
        val window = NightWindow(evening, start, start + 86_400, ZoneId.of("UTC"), Darkness.Astronomical, null, emptyList())
        return NightForecast(
            window, emptyList(), NightScore(Rating.Bad, null, LimitingFactor.NONE),
            NightScore(deepSky, Interval(windowStart, windowStart + 6 * 3600), LimitingFactor.NONE),
            Confidence.Normal, Confidence.Normal, 0.0, MoonNight(false, emptyList(), null),
        )
    }

    /** Test: Announces The Best Night Of The Week. */
    @Test
    fun announcesTheBestNightOfTheWeek() {
        val a = AlertHarness(threshold = Rating.Good, kind = ScoreKind.DeepSky)
        a.h.store.updateSettings { it.copy(notificationRule = it.notificationRule.copy(bestNightOfWeek = true)) }
        val nights = listOf(
            night(LocalDate.of(2026, 12, 10), Rating.Poor, utc(2026, 12, 10, 22)),
            night(LocalDate.of(2026, 12, 11), Rating.Good, utc(2026, 12, 11, 22)),
            night(LocalDate.of(2026, 12, 12), Rating.Excellent, utc(2026, 12, 12, 22)),
        )
        val alert = a.check.decideBest(nights, Harness.london, a.h.store.settings.value, utc(2026, 12, 10, 16))!!
        assertEquals("Best night this week", alert.title)
        assertEquals("Sat 12 Dec · Deep sky: Excellent 22:00–04:00 UTC · London", alert.body)
        assertEquals("best-00000000-0000-0000-0000-000000000001-2026-12-12", alert.nightKey)
        assertTrue(alert.isBestNight)
        a.h.store.updateSettings { it.copy(notificationRule = it.notificationRule.copy(bestNightOfWeek = false)) }
        assertNull(a.check.decideBest(nights, Harness.london, a.h.store.settings.value, utc(2026, 12, 10, 16)))
    }

    /** Test: Next Run Is Today Or Tomorrow. */
    @Test
    fun nextRunIsTodayOrTomorrow() {
        val london = ZoneId.of("Europe/London")
        val rule = NotificationRule(enabled = true, hour = 16, minute = 30)
        val morning = LocalDateTime.of(2026, 12, 10, 9, 0).atZone(london).toEpochSecond().toDouble()
        assertEquals(LocalDateTime.of(2026, 12, 10, 16, 30).atZone(london).toEpochSecond().toDouble(), AlertSchedule.nextRun(rule, morning, london))
    }

    /** Test: Next Run Is Tomorrow When Time Passed. */
    @Test
    fun nextRunIsTomorrowWhenTimePassed() {
        val london = ZoneId.of("Europe/London")
        val rule = NotificationRule(enabled = true, hour = 16, minute = 0)
        val evening = LocalDateTime.of(2026, 12, 10, 16, 0).atZone(london).toEpochSecond().toDouble()
        assertEquals(LocalDateTime.of(2026, 12, 11, 16, 0).atZone(london).toEpochSecond().toDouble(), AlertSchedule.nextRun(rule, evening, london))
        // Across the October clock change the run stays at 16:00 local.
        val beforeChange = LocalDateTime.of(2026, 10, 24, 17, 0).atZone(london).toEpochSecond().toDouble()
        assertEquals(LocalDateTime.of(2026, 10, 25, 16, 0).atZone(london).toEpochSecond().toDouble(), AlertSchedule.nextRun(rule, beforeChange, london))
    }

    /** Test: Alert Settings Schedule And Cancel. */
    @Test
    fun alertSettingsScheduleAndCancel() {
        val h = Harness()
        val scheduler = FakeScheduler()
        val display = DisplayContext(Locale.UK, true, ZoneId.of("Europe/London"))
        val alert = AlertSettingsViewModel(h.store, scheduler, SourceStrings, display) { h.now }
        alert.enabled = true
        assertEquals(AlertSchedule.nextRun(h.store.settings.value.notificationRule, h.now, display.deviceZone), scheduler.scheduledAt)
        alert.setTime(21, 30)
        assertEquals(21, h.store.settings.value.notificationRule.hour)
        assertEquals(30, h.store.settings.value.notificationRule.minute)
        assertEquals(AlertSchedule.nextRun(h.store.settings.value.notificationRule, h.now, display.deviceZone), scheduler.scheduledAt)
        alert.threshold = Rating.Excellent
        alert.scoreKind = ScoreKind.DeepSky
        alert.placeId = Harness.london.id
        alert.bestNightOfWeek = true
        assertEquals(NotificationRule(true, Harness.london.id, ScoreKind.DeepSky, Rating.Excellent, 21, 30, true), h.store.settings.value.notificationRule)
        alert.enabled = false
        assertNull(scheduler.scheduledAt)
        assertEquals(1, scheduler.cancels)

        // Startup makes the schedule match the settings.
        val fresh = FakeScheduler().apply { scheduledAt = 1.0 }
        AlertSettingsViewModel(h.store, fresh, SourceStrings, display) { h.now }.sync()
        assertNull(fresh.scheduledAt)
        h.store.updateSettings { it.copy(notificationRule = it.notificationRule.copy(enabled = true)) }
        AlertSettingsViewModel(h.store, fresh, SourceStrings, display) { h.now }.sync()
        assertNotNull(fresh.scheduledAt)
    }

    /** Opening the app must not move or cancel a pending or running check; only the user's own changes replace it. */
    @Test
    fun startupKeepsTheScheduledCheckAndChangesReplaceIt() {
        val h = Harness()
        h.store.updateSettings { it.copy(notificationRule = it.notificationRule.copy(enabled = true)) }
        val scheduler = FakeScheduler()
        val display = DisplayContext(Locale.UK, true, ZoneId.of("Europe/London"))
        val alert = AlertSettingsViewModel(h.store, scheduler, SourceStrings, display) { h.now }
        alert.sync()
        assertEquals(SchedulePolicy.Keep, scheduler.policy)
        alert.sync(SchedulePolicy.AfterCurrent)
        assertEquals(SchedulePolicy.AfterCurrent, scheduler.policy)
        alert.setTime(22, 15)
        assertEquals(SchedulePolicy.Replace, scheduler.policy)
        alert.enabled = false
        alert.enabled = true
        assertEquals(SchedulePolicy.Replace, scheduler.policy)
    }

    /** Test: Alert Settings List Places Kinds And Ratings. */
    @Test
    fun alertSettingsListPlacesKindsAndRatings() {
        val h = Harness()
        val alert = AlertSettingsViewModel(h.store, FakeScheduler(), SourceStrings, DisplayContext(Locale.UK, true)) { h.now }
        assertEquals(listOf("Current location", "London"), alert.placeOptions.map { it.label })
        assertNull(alert.placeOptions[0].value)
        assertEquals(listOf("Planetary", "Deep sky", "Either"), alert.kindOptions.map { it.label })
        assertEquals(listOf("Excellent", "Good", "Fair", "Poor", "Bad"), alert.thresholdOptions.map { it.label })
        assertFalse(alert.bestNightOfWeek)
    }

    /** Test: Sent Night Keys Survive Another Store Writing Settings. */
    @Test
    fun sentNightKeysSurviveAnotherStoreWritingSettings() {
        val h = Harness()
        AppStore(h.directory).recordSent("night-1")
        h.store.updateSettings { it.copy(timeDisplay = TimeDisplay.Utc) }
        assertTrue("night-1" in AppStore(h.directory).sentNightKeys)
        assertTrue("night-1" in h.store.sentNightKeys)
        assertEquals(TimeDisplay.Utc, AppStore(h.directory).settings.value.timeDisplay)
    }
}
