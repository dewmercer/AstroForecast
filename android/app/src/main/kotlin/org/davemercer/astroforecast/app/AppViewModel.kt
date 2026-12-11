package org.davemercer.astroforecast.app

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import org.davemercer.astroforecast.core.widget.NightLink
import org.davemercer.astroforecast.viewmodels.DisplayContext
import org.davemercer.astroforecast.viewmodels.NightsViewModel
import java.util.UUID

/**
 * Holds the main screen's [NightsViewModel] across rotation. Created per language and 12/24-hour setting (the
 * screen keys it by them), since the night text is built in that language.
 */
class AppViewModel(val graph: AppGraph, val display: DisplayContext) : ViewModel() {
    val nights = NightsViewModel(graph.client, graph.store, graph.strings, display, viewModelScope).apply {
        prefetchesOtherPlaces = true
    }

    private var shownPlaceId: UUID? = graph.store.selectedPlace?.id

    init {
        nights.load()
        // A change of place or weather model loads; any other change (units, Bortle, ignoring the Moon) rebuilds.
        viewModelScope.launch {
            graph.store.changes.drop(1).collect {
                val place = graph.store.selectedPlace?.id
                if (place != shownPlaceId || nights.needsLoad) {
                    shownPlaceId = place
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
enum class Screen { Nights, Night, Places, AddPlace, Settings, About, Log }
