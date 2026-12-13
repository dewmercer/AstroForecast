// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/places/PlacesScreen.kt
//
// Purpose:
//   The places screen: the current location and saved places, with rename, light pollution, reordering
//   and delete.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.places

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.MyLocation
import androidx.compose.material.icons.filled.Place
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.launch
import org.davemercer.astroforecast.app.AppViewModel
import org.davemercer.astroforecast.app.ui.LocalText
import org.davemercer.astroforecast.viewmodels.PlaceRowViewModel
import java.util.UUID

/**
 * The current location and the saved places. Tapping one shows it; each saved place's menu renames it, sets its
 * light pollution, moves it up or down, or deletes it (with Undo).
 *
 * @param model The app's view model.
 * @param onBack Goes back.
 * @param onAdd Opens the add-place search.
 * @param onOpenAppSettings Opens the system's page for the app, to allow location.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlacesScreen(model: AppViewModel, onBack: () -> Unit, onAdd: () -> Unit, onOpenAppSettings: () -> Unit) {
    val text = LocalText.current
    val places = model.places
    val store = model.graph.store
    val version by store.changes.collectAsStateWithLifecycle()
    // Read here, per change, so the list sees new rows (a lazy list's content lambda isn't re-run on its own).
    val rows = remember(version) { places.rows }
    val selectedId = remember(version) { store.selectedPlace?.id }
    val message by places.locationMessage.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    var renaming by remember { mutableStateOf<PlaceRowViewModel?>(null) }
    var bortleFor by remember { mutableStateOf<PlaceRowViewModel?>(null) }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(text["Places"]) },
                navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = text["Back"]) } },
                actions = { IconButton(onClick = onAdd) { Icon(Icons.Default.Add, contentDescription = text["Add a place"]) } },
            )
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        LazyColumn(Modifier.padding(padding).fillMaxSize(), contentPadding = PaddingValues(vertical = 8.dp)) {
            message?.let { note ->
                item(key = "location") {
                    ListItem(
                        headlineContent = { Text(note) },
                        supportingContent = {
                            TextButton(onClick = onOpenAppSettings, contentPadding = PaddingValues(0.dp)) { Text(text["Open app settings"]) }
                        },
                    )
                }
            }
            items(rows, key = { it.id }) { row ->
                PlaceRow(
                    row,
                    selected = selectedId == row.id,
                    onOpen = {
                        store.selectedPlaceId = row.id
                        onBack()
                    },
                    onRename = { renaming = row },
                    onBortle = { bortleFor = row },
                    onMoveUp = { places.moveUp(row.id) },
                    onMoveDown = { places.moveDown(row.id) },
                    onDelete = {
                        val index = store.saved.indexOfFirst { it.id == row.id }
                        val place = store.saved.getOrNull(index) ?: return@PlaceRow
                        places.delete(row.id)
                        scope.launch {
                            val result = snackbar.showSnackbar(text.t("Deleted: %@", place.name), text["Undo"], duration = SnackbarDuration.Long)
                            if (result == SnackbarResult.ActionPerformed) {
                                store.addPlace(place)
                                store.movePlace(store.saved.size - 1, index.coerceAtMost(store.saved.size - 1))
                            }
                        }
                    },
                )
            }
        }
    }

    renaming?.let { row ->
        RenameDialog(row.name, onDismiss = { renaming = null }, onSave = { places.rename(row.id, it); renaming = null })
    }
    bortleFor?.let { row ->
        BortleDialog(model, row.id, row.bortle, onDismiss = { bortleFor = null })
    }
}

/**
 * A place in the list, with its menu for a saved place.
 *
 * @param row The place's row.
 * @param selected Whether it is the place shown.
 * @param onOpen Shows the place.
 * @param onRename Opens the rename dialog.
 * @param onBortle Opens the light-pollution dialog.
 * @param onMoveUp Moves the place up one.
 * @param onMoveDown Moves the place down one.
 * @param onDelete Deletes the place.
 */
@Composable
private fun PlaceRow(
    row: PlaceRowViewModel,
    selected: Boolean,
    onOpen: () -> Unit,
    onRename: () -> Unit,
    onBortle: () -> Unit,
    onMoveUp: () -> Unit,
    onMoveDown: () -> Unit,
    onDelete: () -> Unit,
) {
    val text = LocalText.current
    var menu by remember { mutableStateOf(false) }
    ListItem(
        modifier = Modifier.clickable(onClick = onOpen),
        leadingContent = {
            Icon(if (row.isCurrentLocation) Icons.Default.MyLocation else Icons.Default.Place, contentDescription = null,
                tint = if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
        },
        headlineContent = { Text(row.name) },
        supportingContent = { Text(row.detail) },
        trailingContent = {
            if (row.canEdit) {
                Box {
                    IconButton(onClick = { menu = true }) { Icon(Icons.Default.MoreVert, contentDescription = text["Edit"]) }
                    DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                        DropdownMenuItem(text = { Text(text["Rename"]) }, onClick = { menu = false; onRename() })
                        DropdownMenuItem(text = { Text(text["Light pollution"]) }, onClick = { menu = false; onBortle() })
                        if (row.canMoveUp) DropdownMenuItem(text = { Text(text["Move up"]) }, onClick = { menu = false; onMoveUp() })
                        if (row.canMoveDown) DropdownMenuItem(text = { Text(text["Move down"]) }, onClick = { menu = false; onMoveDown() })
                        DropdownMenuItem(text = { Text(text["Delete"]) }, onClick = { menu = false; onDelete() })
                    }
                }
            }
        },
    )
}

/**
 * Renames a place.
 *
 * @param name The current name.
 * @param onDismiss Closes the dialog.
 * @param onSave Called with the new name.
 */
@Composable
private fun RenameDialog(name: String, onDismiss: () -> Unit, onSave: (String) -> Unit) {
    val text = LocalText.current
    var value by remember { mutableStateOf(name) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(text["Rename place"]) },
        text = { OutlinedTextField(value, { value = it }, label = { Text(text["Name"]) }, singleLine = true) },
        confirmButton = { TextButton(onClick = { onSave(value) }, enabled = value.isNotBlank()) { Text(text["Save"]) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(text["Cancel"]) } },
    )
}

/**
 * Sets or clears a place's Bortle class.
 *
 * @param model The app's view model.
 * @param id The place's id.
 * @param current The class set, or null.
 * @param onDismiss Closes the dialog.
 */
@Composable
private fun BortleDialog(model: AppViewModel, id: UUID, current: Int?, onDismiss: () -> Unit) {
    val text = LocalText.current
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(text["Light pollution"]) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(0.dp)) {
                model.places.bortleOptions.forEach { option ->
                    ListItem(
                        modifier = Modifier
                            .fillMaxWidth()
                            .selectable(selected = option.value == current, role = Role.RadioButton) {
                                model.places.setBortle(id, option.value)
                                onDismiss()
                            },
                        leadingContent = { RadioButton(selected = option.value == current, onClick = null) },
                        headlineContent = { Text(option.label) },
                    )
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(text["Cancel"]) } },
    )
}
