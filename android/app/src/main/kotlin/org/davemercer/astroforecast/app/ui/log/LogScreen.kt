// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/log/LogScreen.kt
//
// Purpose:
//   The observing log screen: the entries and the forecast accuracy summary.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.log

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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import org.davemercer.astroforecast.app.AppViewModel
import org.davemercer.astroforecast.app.ui.LocalText

/**
 * The observing log: how the forecast compared with what was seen, then each night logged, newest first.
 *
 * @param model The app's view model.
 * @param onBack Goes back.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LogScreen(model: AppViewModel, onBack: () -> Unit) {
    val text = LocalText.current
    val entries by model.graph.log.entriesFlow.collectAsStateWithLifecycle()
    val rows = remember(entries) { model.log.rows }
    val accuracy = remember(entries) { model.log.accuracy }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(text["Observing log"]) },
                navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = text["Back"]) } },
            )
        },
        floatingActionButton = {
            ExtendedFloatingActionButton(
                onClick = { model.newLogEntry() },
                icon = { Icon(Icons.Default.Add, contentDescription = null) },
                text = { Text(text["New entry"]) },
            )
        },
    ) { padding ->
        if (rows.isEmpty()) {
            Box(Modifier.padding(padding).fillMaxSize().padding(32.dp), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(text["No observations yet"], style = MaterialTheme.typography.titleMedium)
                    Text(text["Log a night to compare what you saw with the forecast."], textAlign = TextAlign.Center)
                }
            }
            return@Scaffold
        }
        LazyColumn(Modifier.padding(padding).fillMaxSize(), contentPadding = PaddingValues(bottom = 96.dp)) {
            if (accuracy.isNotEmpty()) {
                item(key = "accuracy") {
                    Card(Modifier.fillMaxWidth().padding(16.dp)) {
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text(model.log.accuracyHeading, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                            accuracy.forEach { lines -> lines.forEach { Text(it, style = MaterialTheme.typography.bodyMedium) } }
                        }
                    }
                }
            }
            items(rows, key = { it.id }) { row ->
                ListItem(
                    modifier = Modifier.clickable { model.editLogEntry(row.id) },
                    headlineContent = { Text(row.date + " · " + row.place) },
                    supportingContent = {
                        Column {
                            row.seen?.let { Text(it) }
                            row.forecast?.let { Text(it, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                            row.targets?.let { Text(it, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                        }
                    },
                )
            }
        }
    }
}
