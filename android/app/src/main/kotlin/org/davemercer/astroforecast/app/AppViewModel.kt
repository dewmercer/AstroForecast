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

/**
 * Holds the main screen's [NightsViewModel] across rotation. Created per language and 12/24-hour setting (the
 * screen keys it by them), since the night text is built in that language.
 */
class AppViewModel(val graph: AppGraph, val display: DisplayContext, val location: LocationProvider) : ViewModel() {
    val nights = NightsViewModel(graph.client, graph.store, graph.strings, display, viewModelScope).apply {
        prefetchesOtherPlaces = true
    }

    val places = PlacesViewModel(graph.store, location, graph.strings, display)

    val log = LogViewModel(graph.log, graph.strings, { graph.store.settings.value }, display)

    /** The log entry being edited: a draft from the night on screen for a new one. */
    var editing: LogEntry? = null
        private set

    fun newLogEntry() {
        val now = System.currentTimeMillis() / 1000.0
        editing = LogViewModel.draft(nights.selectedNight.value?.night, nights.place, now)
        push(Screen.LogEditor)
    }

    fun editLogEntry(id: UUID) {
        editing = log.entry(id) ?: return
        push(Screen.LogEditor)
    }

    val alert = AlertSettingsViewModel(graph.store, graph.scheduler, graph.strings, display)

    /** A fresh add-place search each time the screen opens. */
    fun addPlace() = AddPlaceViewModel(graph.client, graph.strings, display, graph.store)

    /** Reads the location (when allowed) and, through the store, reloads if it moved. */
    fun refreshLocation() {
        // Called at launch and on every return to the app: one read at a time.
        if (locating?.isActive == true) return
        locating = viewModelScope.launch { places.refreshLocation() }
    }

    private var locating: Job? = null

    /** The place and forecast grid on screen: a change of either (a new place, or the current location moving) loads. */
    private var shown = shownKey()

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

    fun refresh() = nights.load(forceRefresh = true)

    private val stack = MutableStateFlow<List<Screen>>(listOf(Screen.Nights))

    /** The screens open, the main list first; the last is on top. */
    val screens: StateFlow<List<Screen>> = stack.asStateFlow()

    fun push(screen: Screen) {
        stack.value = stack.value + screen
    }

    /** Closes the top screen; false when only the list is open (back then leaves the app). */
    fun pop(): Boolean {
        if (stack.value.size <= 1) return false
        stack.value = stack.value.dropLast(1)
        return true
    }

    /** Back to the nights list alone. */
    fun home() {
        stack.value = listOf(Screen.Nights)
    }

    /** Shows a night in detail, replacing any detail already open. */
    fun openNight(id: Double) {
        nights.selectNight(id)
        stack.value = listOf(Screen.Nights, Screen.Night)
    }

    /** `astroforecast://night?place=…&date=…` from a widget or notification: that place, that night. */
    fun open(link: NightLink) {
        nights.openNight(link.placeId, link.date)
        stack.value = listOf(Screen.Nights, Screen.Night)
    }
}

/** The app's screens, as a back stack. */
enum class Screen { Nights, Night, Places, AddPlace, Settings, About, Log, LogEditor }
