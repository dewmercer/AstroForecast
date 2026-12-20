// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/places/AddPlaceScreen.kt
//
// Purpose:
//   The add-place screen: search by name or type coordinates.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.places

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Place
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import org.davemercer.astroforecast.app.AppViewModel
import org.davemercer.astroforecast.app.ui.LocalText

/**
 * Search for a place by name (Open-Meteo geocoding) or type coordinates; adding one shows its forecast.
 *
 * @param model The app's view model.
 * @param onBack Goes back.
 * @param onAdded Called once a place is added.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AddPlaceScreen(model: AppViewModel, onBack: () -> Unit, onAdded: () -> Unit) {
    val text = LocalText.current
    val add = remember { model.addPlace() }
    var query by remember { mutableStateOf("") }
    var name by remember { mutableStateOf("") }
    val results by add.results.collectAsStateWithLifecycle()
    val parsed by add.parsedCoordinate.collectAsStateWithLifecycle()
    val outOfRange by add.coordinatesOutOfRange.collectAsStateWithLifecycle()
    val searching by add.isSearching.collectAsStateWithLifecycle()
    val failed by add.searchFailed.collectAsStateWithLifecycle()
    val focus = remember { FocusRequester() }

    // Each change restarts the search, cancelling the previous one.
    LaunchedEffect(query) {
        add.query = query
        add.update()
    }
    LaunchedEffect(Unit) { focus.requestFocus() }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(text["Add a place"]) },
                navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = text["Back"]) } },
            )
        },
    ) { padding ->
        Column(Modifier.padding(padding).fillMaxSize().padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                query,
                { query = it },
                label = { Text(text["City, place or coordinates"]) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                modifier = Modifier.fillMaxWidth().focusRequester(focus),
            )
            if (searching) LinearProgressIndicator(Modifier.fillMaxWidth())
            if (failed) Text(text["Couldn’t search — check your connection"], color = MaterialTheme.colorScheme.error)
            if (outOfRange) Text(text["Coordinates out of range"], color = MaterialTheme.colorScheme.error)
            parsed?.let { coordinate ->
                Text(text["Coordinates"], style = MaterialTheme.typography.titleSmall)
                OutlinedTextField(name, { name = it }, label = { Text(text["Name"]) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                Button(onClick = {
                    val place = add.placeFrom(coordinate, name)
                    add.add(place)
                    model.placeAdded(place.id)
                    onAdded()
                }) { Text(text["Use coordinates"]) }
            }
            LazyColumn(Modifier.fillMaxSize()) {
                items(results, key = { it.id }) { result ->
                    ListItem(
                        modifier = Modifier.clickable {
                            val place = add.placeFrom(result)
                            add.add(place)
                            model.placeAdded(place.id)
                            onAdded()
                        },
                        leadingContent = { Icon(Icons.Default.Place, contentDescription = null) },
                        headlineContent = { Text(result.name) },
                        supportingContent = { Text(listOfNotNull(result.admin1, result.country).joinToString(", ")) },
                    )
                }
            }
        }
    }
}
