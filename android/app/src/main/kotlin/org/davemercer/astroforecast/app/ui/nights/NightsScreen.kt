// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/nights/NightsScreen.kt
//
// Purpose:
//   The main screen: the place picker, the week's nights, pull to refresh, and the loading, empty and
//   error states.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.nights

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import org.davemercer.astroforecast.app.AppViewModel
import org.davemercer.astroforecast.app.ui.LocalText
import org.davemercer.astroforecast.viewmodels.NightsState

/**
 * Where the overflow menu and the empty state lead.
 *
 * @property onPlaces Opens the places screen.
 * @property onAddPlace Opens the add-place search.
 * @property onSettings Opens Settings.
 * @property onLog Opens the observing log.
 * @property onAbout Opens About.
 * @property onOpenAppSettings Opens the system's page for the app.
 */
class NightsActions(
    val onPlaces: () -> Unit = {},
    val onAddPlace: () -> Unit = {},
    val onSettings: () -> Unit = {},
    val onLog: () -> Unit = {},
    val onAbout: () -> Unit = {},
    val onOpenAppSettings: () -> Unit = {},
)

/**
 * The main list: the place picker, the week's nights, pull to refresh, and the loading, empty and error states.
 *
 * @param model The app's view model.
 * @param onOpenNight Opens a night by its id.
 * @param actions Where the menu and empty state lead; nowhere by default.
 * @param selectedId The selected night's id, highlighted in the two-pane layout, or null.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NightsScreen(
    model: AppViewModel,
    onOpenNight: (Double) -> Unit,
    actions: NightsActions = NightsActions(),
    selectedId: Double? = null,
) {
    val text = LocalText.current
    val nights = model.nights
    val state by nights.state.collectAsStateWithLifecycle()
    val cards by nights.nights.collectAsStateWithLifecycle()
    val refreshing by nights.isRefreshing.collectAsStateWithLifecycle()
    val stale by nights.staleBanner.collectAsStateWithLifecycle()
    val lightNotice by model.graph.autoBortle.failureNotice.collectAsStateWithLifecycle()
    val dimmed by nights.isDimmed.collectAsStateWithLifecycle()
    val error by nights.errorMessage.collectAsStateWithLifecycle()
    val locating by model.places.isSettlingLocation.collectAsStateWithLifecycle()
    val version by model.graph.store.changes.collectAsStateWithLifecycle()

    Scaffold(
        topBar = {
            TopAppBar(
                title = { PlacePicker(model, actions, version) },
                actions = {
                    IconButton(onClick = { model.refresh() }) { Icon(Icons.Default.Refresh, contentDescription = text["Refresh"]) }
                    OverflowMenu(actions)
                },
            )
        },
    ) { padding ->
        Box(Modifier.padding(padding).fillMaxSize()) {
            // No place yet, but the permission prompt is up or the first fix is on its way: don't ask for one.
            when (if (state == NightsState.NoPlace && locating) NightsState.Loading else state) {
                NightsState.Loading -> Centered {
                    CircularProgressIndicator()
                    Text(text["Loading forecast…"], style = MaterialTheme.typography.bodyMedium)
                }
                NightsState.NoPlace -> Centered {
                    Text(text["No places yet"], style = MaterialTheme.typography.titleMedium)
                    Text(text["Add a place or allow location"], textAlign = TextAlign.Center)
                    Button(onClick = actions.onAddPlace) { Text(text["Add a place"]) }
                    OutlinedButton(onClick = actions.onOpenAppSettings) { Text(text["Open app settings"]) }
                }
                NightsState.Unavailable -> Centered {
                    Text(text["Couldn’t load the forecast"], style = MaterialTheme.typography.titleMedium)
                    error?.let { Text(it, textAlign = TextAlign.Center) }
                    Button(onClick = { model.refresh() }) { Text(text["Retry"]) }
                }
                NightsState.Forecast, NightsState.NoDarkHours -> PullToRefreshBox(
                    isRefreshing = refreshing,
                    onRefresh = { model.refresh() },
                    modifier = Modifier.fillMaxSize(),
                ) {
                    LazyColumn(
                        contentPadding = PaddingValues(16.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                        modifier = Modifier.fillMaxSize(),
                    ) {
                        stale?.let { banner ->
                            item(key = "stale") {
                                Surface(color = MaterialTheme.colorScheme.errorContainer, shape = MaterialTheme.shapes.medium) {
                                    Text(banner, Modifier.fillMaxWidth().padding(12.dp), color = MaterialTheme.colorScheme.onErrorContainer)
                                }
                            }
                        }
                        if (lightNotice) {
                            item(key = "lightNotice") {
                                Surface(color = MaterialTheme.colorScheme.tertiaryContainer, shape = MaterialTheme.shapes.medium) {
                                    Row(Modifier.fillMaxWidth().padding(start = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                                        Text(
                                            text["The sky brightness for this place couldn’t be downloaded, so the deep-sky score isn’t adjusted for light pollution."],
                                            Modifier.weight(1f).padding(vertical = 12.dp),
                                            color = MaterialTheme.colorScheme.onTertiaryContainer,
                                        )
                                        IconButton(onClick = { model.graph.autoBortle.dismissNotice() }) {
                                            Icon(Icons.Default.Close, contentDescription = text["Dismiss"])
                                        }
                                    }
                                }
                            }
                        }
                        items(cards, key = { it.id }) { card ->
                            NightRow(card, selected = card.id == selectedId, dimmed = dimmed, onOpen = { onOpenNight(card.id) })
                        }
                    }
                }
            }
        }
    }
}

/**
 * Centres content on the screen, for the loading, empty and error states.
 *
 * @param content What is centred.
 */
@Composable
private fun Centered(content: @Composable () -> Unit) {
    Column(
        Modifier.fillMaxSize().padding(32.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) { content() }
}

/**
 * The selected place's name; tapping lists every place, then "Manage places…".
 *
 * @param model The app's view model.
 * @param actions Where "Manage places…" leads.
 * @param version The store's change count; the places are re-read when it changes.
 */
@Composable
private fun PlacePicker(model: AppViewModel, actions: NightsActions, version: Long) {
    val text = LocalText.current
    val store = model.graph.store
    var open by remember { mutableStateOf(false) }
    // Re-read the places whenever the store changes.
    val selected = remember(version) { store.selectedPlace }
    val all = remember(version) { store.allPlaces }
    Box {
        TextButton(onClick = { open = true }) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    selected?.name ?: text["No place"],
                    style = MaterialTheme.typography.titleLarge,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Icon(Icons.Default.ArrowDropDown, contentDescription = null)
            }
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            all.forEach { place ->
                DropdownMenuItem(
                    text = { Text(place.name) },
                    onClick = {
                        open = false
                        store.selectedPlaceId = place.id
                    },
                )
            }
            HorizontalDivider()
            DropdownMenuItem(text = { Text(text["Manage places…"]) }, onClick = { open = false; actions.onPlaces() })
        }
    }
}

/**
 * The overflow menu: places, observing log, settings and about.
 *
 * @param actions Where its items lead.
 */
@Composable
private fun OverflowMenu(actions: NightsActions) {
    val text = LocalText.current
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton(onClick = { open = true }) { Icon(Icons.Default.MoreVert, contentDescription = text["Settings"]) }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            DropdownMenuItem(text = { Text(text["Places"]) }, onClick = { open = false; actions.onPlaces() })
            DropdownMenuItem(text = { Text(text["Observing log"]) }, onClick = { open = false; actions.onLog() })
            DropdownMenuItem(text = { Text(text["Settings"]) }, onClick = { open = false; actions.onSettings() })
            DropdownMenuItem(text = { Text(text["About"]) }, onClick = { open = false; actions.onAbout() })
        }
    }
}
