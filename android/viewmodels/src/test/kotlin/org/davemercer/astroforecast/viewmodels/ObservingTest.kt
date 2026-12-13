// android/viewmodels/src/test/kotlin/org/davemercer/astroforecast/viewmodels/ObservingTest.kt
//
// Purpose:
//   Tests for the Observing settings: windows, twilight, consecutive hours, reset, and the grid's
//   window marks.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.viewmodels

import org.davemercer.astroforecast.core.forecast.NightRatingOptions
import org.davemercer.astroforecast.core.forecast.ObservationWindow
import org.davemercer.astroforecast.core.notifications.NotificationRule
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.time.Instant
import java.util.Locale

// Ported from ObservingTests.cs: observation windows, ignoring twilight, consecutive hours and resetting the settings.
/** Tests for the Observing settings: windows, twilight, consecutive hours, reset, and the grid's window marks. */
class ObservingTest {
    /** British English, 24-hour. */
    private val display = DisplayContext(Locale.UK, true)

    /** Test: Observing Defaults And Round Trips. */
    @Test
    fun observingDefaultsAndRoundTrips() {
        val h = Harness()
        val settings = SettingsViewModel(h.store, SourceStrings, display)
        assertEquals(NightRatingOptions(), settings.nightRating)

        settings.addObservationWindow()
        settings.addObservationWindow()
        assertFalse(settings.canAddObservationWindow)
        settings.addObservationWindow()
        settings.setObservationWindow(1, startHour = 3)
        settings.ignoreTwilight = true
        settings.consecutiveHours = 3

        val expected = NightRatingOptions(listOf(ObservationWindow(19, 24), ObservationWindow(3, 6)), true, 3)
        assertEquals(expected, AppStore(h.directory).settings.value.nightRating)

        settings.removeObservationWindow(0)
        assertEquals(listOf(ObservationWindow(3, 6)), AppStore(h.directory).settings.value.nightRating.windows)
        assertEquals("Window 2", settings.windowLabel(1))
        settings.consecutiveHours = 40
        assertEquals(NightRatingOptions.MAXIMUM_CONSECUTIVE_HOURS, settings.consecutiveHours)
    }

    /** Test: Hour Options Follow The Clock. */
    @Test
    fun hourOptionsFollowTheClock() {
        val h = Harness()
        val settings = SettingsViewModel(h.store, SourceStrings, display).apply { clock = ClockFormat.TwentyFourHour }
        assertEquals(Option("19:00", 19), settings.startHourOptions[19])
        assertEquals(Option("00:00", 24), settings.endHourOptions.last())
        assertEquals(24, settings.startHourOptions.size)
    }

    /** Test: Reset Restores Defaults And Keeps The Place. */
    @Test
    fun resetRestoresDefaultsAndKeepsThePlace() {
        val h = Harness()
        val settings = SettingsViewModel(h.store, SourceStrings, display)
        h.store.selectedPlaceId = Harness.london.id
        settings.timeDisplay = TimeDisplay.Utc
        settings.clock = ClockFormat.TwelveHour
        settings.speedUnit = SpeedUnit.Knots
        settings.ignoreMoonForDeepSky = true
        settings.ignoreTwilight = true
        h.store.updateSettings { it.copy(notificationRule = NotificationRule(enabled = true)) }

        settings.resetToDefaults()

        assertEquals(AppSettings(selectedPlaceId = Harness.london.id), AppStore(h.directory).settings.value)
    }

    /** Test: Detail Marks Windows And Frames The Scored Hours. */
    @Test
    fun detailMarksWindowsAndFramesTheScoredHours() {
        val h = Harness()
        h.load()
        val plain = h.nights.detail.value!!
        assertFalse(plain.hasObservationWindows)
        assertTrue(plain.columns.all { it.isInWindows })
        assertNull(plain.windowLegend)
        assertTrue(plain.columns.any { it.isScored })

        h.store.updateSettings { it.copy(nightRating = NightRatingOptions(listOf(ObservationWindow(20, 23)), ignoreTwilight = true)) }
        h.nights.rebuild()
        val detail = h.nights.detail.value!!
        val zone = detail.night.window.timeZone
        for (column in detail.columns) {
            val hour = Instant.ofEpochSecond(column.time.toLong()).atZone(zone).hour
            val inside = hour in 20 until 23
            assertEquals(inside, column.isInWindows)
            assertEquals(inside, column.showsWindowBar)
            if (column.isScored) assertTrue(inside)
        }
        assertNotNull(detail.windowLegend)
        assertNotNull(detail.twilightLegend)
        val columns = detail.columns
        for (i in columns.indices) {
            assertEquals(i > 0 && columns[i - 1].isScored, columns[i].framedBefore)
            assertEquals(i < columns.size - 1 && columns[i + 1].isScored, columns[i].framedAfter)
        }
    }
}
