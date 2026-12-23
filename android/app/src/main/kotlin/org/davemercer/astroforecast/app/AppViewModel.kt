// android/app/src/main/kotlin/org/davemercer/astroforecast/app/AppViewModel.kt
//
// Purpose:
//   The app-level view model: the screen view models, the navigation stack, location refreshes and
//   reloading when the place or settings change.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import org.davemercer.astroforecast.core.widget.NightLink
import org.davemercer.astroforecast.app.location.LocationProvider
import org.davemercer.astroforecast.viewmodels.AddPlaceViewModel
import org.davemercer.astroforecast.viewmodels.AlertSettingsViewModel
import org.davemercer.astroforecast.viewmodels.DisplayContext
import org.davemercer.astroforecast.viewmodels.LogViewModel
import org.davemercer.astroforecast.viewmodels.PlacesViewModel
import org.davemercer.astroforecast.core.log.LogEntry
import org.davemercer.astroforecast.viewmodels.NightsViewModel
import java.util.UUID
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map

/**
 * Holds the main screen's [NightsViewModel] across rotation. Created per language and 12/24-hour setting (the
 * screen keys it by them), since the night text is built in that language.
 *
 * @property graph The app's store, cache, client and scheduler.
 * @property display The phone's locale, clock and zone.
 * @property location The phone's location service.
 */
class AppViewModel(val graph: AppGraph, val display: DisplayContext, val location: LocationProvider) : ViewModel() {
    /** The nights screen. */
    val nights = NightsViewModel(graph.client, graph.store, graph.strings, display, viewModelScope).apply {
        prefetchesOtherPlaces = true
    }

    /** The places screen. */
    val places = PlacesViewModel(graph.store, location, graph.strings, display)

    /** The log screen. */
    val log = LogViewModel(graph.log, graph.strings, { graph.store.settings.value }, display)

    /** The log entry being edited: a draft from the night on screen for a new one. */
    var editing: LogEntry? = null
        private set

    /** Opens the log editor with a draft for the night on screen. */
    fun newLogEntry() {
        val now = System.currentTimeMillis() / 1000.0
        editing = LogViewModel.draft(nights.selectedNight.value?.night, nights.place, now)
        push(Screen.LogEditor)
    }

    /**
     * Opens the log editor on an entry; an unknown id does nothing.
     *
     * @param id The entry's id.
     */
    fun editLogEntry(id: UUID) {
        editing = log.entry(id) ?: return
        push(Screen.LogEditor)
    }

    /** The evening alert's settings. */
    val alert = AlertSettingsViewModel(graph.store, graph.scheduler, graph.strings, display)

    /**
     * A fresh add-place search each time the screen opens.
     *
     * @return The add-place view model.
     */
    fun addPlace() = AddPlaceViewModel(graph.client, graph.strings, display, graph.store)

    /** Reads the location (when allowed) and, through the store, reloads if it moved. */
    fun refreshLocation() {
        // Called at launch and on every return to the app: one read at a time.
        if (locating?.isActive == true) return
        locating = viewModelScope.launch {
            places.refreshLocation()
            // The location may have moved far enough to need its Bortle class looked up again.
            graph.autoBortle.updateAll()
        }
    }

    /** The location read in flight, or null. */
    private var locating: Job? = null

    /** The place and forecast grid on screen: a change of either (a new place, or the current location moving) loads. */
    private var shown = shownKey()

    /**
     * The place on screen and its forecast-grid point.
     *
     * @return The place's id and grid point, either null when there is no place.
     */
    private fun shownKey(): Pair<UUID?, Pair<Double, Double>?> {
        val place = graph.store.selectedPlace
        return place?.id to place?.coordinate?.forecastGrid?.let { it.latitude to it.longitude }
    }

    init {
        nights.load()
        // The app may have been updated or the phone's clock or zone changed: make the schedule match the settings.
        alert.sync()
        // The widgets follow the app ("Same as app") and share its forecast cache: redraw them after each load.
        viewModelScope.launch {
            nights.nights.drop(1).collect { if (it.isNotEmpty()) graph.refreshWidgets() }
        }
        // Turning "Set Bortle class automatically" on (and every launch with it on) looks up places without a class.
        viewModelScope.launch {
            graph.store.settings.map { it.autoBortle }.distinctUntilChanged().collect { if (it) graph.autoBortle.updateAll() }
        }
        // A change of place, location or weather model loads; any other change (units, Bortle, ignoring the Moon)
        // rebuilds from the forecast already loaded.
        viewModelScope.launch {
            graph.store.changes.drop(1).collect {
                val key = shownKey()
                if (key != shown || nights.needsLoad) {
                    shown = key
                    nights.load()
                } else {
                    nights.rebuild()
                }
            }
        }
    }

    /**
     * Refetches the forecast (a manual refresh).
     *
     * @return The load.
     */
    fun refresh() {
        nights.load(forceRefresh = true)
        viewModelScope.launch { graph.autoBortle.updateAll() }
    }

    /**
     * Looks up a newly added place's Bortle class (when the setting is on and the place has none).
     *
     * @param id The new place's id.
     */
    fun placeAdded(id: UUID) {
        viewModelScope.launch { graph.autoBortle.update(id) }
    }

    /** The refused-location screen's Continue: closes it, adding Rome (and looking up its Bortle class) without places. */
    fun continueWithoutLocation() {
        places.continueWithoutLocation()?.let { placeAdded(it.id) }
    }

    /** Backs `screens`. */
    private val stack = MutableStateFlow<List<Screen>>(listOf(Screen.Nights))

    /** The screens open, the main list first; the last is on top. */
    val screens: StateFlow<List<Screen>> = stack.asStateFlow()

    /**
     * Opens a screen on top.
     *
     * @param screen The screen.
     */
    fun push(screen: Screen) {
        stack.value = stack.value + screen
    }

    /**
     * Closes the top screen; false when only the list is open (back then leaves the app).
     *
     * @return True when a screen was closed.
     */
    fun pop(): Boolean {
        if (stack.value.size <= 1) return false
        stack.value = stack.value.dropLast(1)
        return true
    }

    /** Back to the nights list alone. */
    fun home() {
        stack.value = listOf(Screen.Nights)
    }

    /**
     * Shows a night in detail, replacing any detail already open.
     *
     * @param id The night's id (its window start).
     */
    fun openNight(id: Double) {
        nights.selectNight(id)
        stack.value = listOf(Screen.Nights, Screen.Night)
    }

    /**
     * `astroforecast://night?place=…&date=…` from a widget or notification: that place, that night.
     *
     * @param link The night link.
     */
    fun open(link: NightLink) {
        nights.openNight(link.placeId, link.date)
        stack.value = listOf(Screen.Nights, Screen.Night)
    }
}

/** The app's screens, as a back stack. */
enum class Screen {
    /** The list of nights. */
    Nights,
    /** One night's details. */
    Night,
    /** The places list. */
    Places,
    /** Adding a place. */
    AddPlace,
    /** The settings. */
    Settings,
    /** About the app. */
    About,
    /** The observing log. */
    Log,
    /** Editing one log entry. */
    LogEditor,
}
