package org.davemercer.astroforecast.app

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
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
}
