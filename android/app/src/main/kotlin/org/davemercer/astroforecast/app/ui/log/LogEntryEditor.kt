// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/log/LogEntryEditor.kt
//
// Purpose:
//   The observing-log editor: the night's date, place, what was seen and notes.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.log

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import org.davemercer.astroforecast.app.AppViewModel
import org.davemercer.astroforecast.app.ui.LocalText
import org.davemercer.astroforecast.app.ui.settings.ChoiceSetting
import org.davemercer.astroforecast.app.ui.settings.LinkSetting
import org.davemercer.astroforecast.app.ui.settings.SectionHeader
import org.davemercer.astroforecast.core.log.LogEntry
import org.davemercer.astroforecast.viewmodels.Formats
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset

/**
 * A log entry: when and where, how the seeing and transparency were, targets and notes. A new entry starts from the
 * night on screen with its forecast scores, so the log can compare them.
 *
 * @param model The app's view model.
 * @param entry The entry being edited (a draft for a new one).
 * @param onDone Called when the editor closes, saved or not.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LogEntryEditor(model: AppViewModel, entry: LogEntry, onDone: () -> Unit) {
    val text = LocalText.current
    val isNew = model.log.entry(entry.id) == null
    var draft by remember { mutableStateOf(entry) }
    var pickingDate by remember { mutableStateOf(false) }
    val formats = remember { Formats(text, model.display, model.graph.store.settings.value.clock) }
    val zone = ZoneId.systemDefault()

    /** Saves the draft, stamped with the time now, and closes the editor. */
    fun save() {
        model.log.save(draft.copy(placeName = draft.placeName.trim(), modified = System.currentTimeMillis() / 1000.0))
        onDone()
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(if (isNew) text["New entry"] else text["Edit entry"]) },
                navigationIcon = { IconButton(onClick = onDone) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = text["Cancel"]) } },
                actions = {
                    if (!isNew) {
                        IconButton(onClick = { model.log.delete(entry.id); onDone() }) {
                            Icon(Icons.Default.Delete, contentDescription = text["Delete"])
                        }
                    }
                    TextButton(onClick = ::save) { Text(text["Save"]) }
                },
            )
        },
    ) { padding ->
        Column(Modifier.padding(padding).fillMaxSize().verticalScroll(rememberScrollState())) {
            LinkSetting(text["Date"], formats.day(Instant.ofEpochSecond(draft.date.toLong()).atZone(zone).toLocalDate())) { pickingDate = true }
            Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(draft.placeName, { draft = draft.copy(placeName = it) }, label = { Text(text["Place"]) },
                    singleLine = true, modifier = Modifier.fillMaxWidth())
            }
            SectionHeader(text["How was the sky?"])
            ChoiceSetting(text["Seeing"], model.log.ratingOptions, draft.seeing) { draft = draft.copy(seeing = it) }
            ChoiceSetting(text["Transparency"], model.log.ratingOptions, draft.transparency) { draft = draft.copy(transparency = it) }
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(draft.targets, { draft = draft.copy(targets = it) }, label = { Text(text["Targets"]) },
                    modifier = Modifier.fillMaxWidth())
                OutlinedTextField(draft.notes, { draft = draft.copy(notes = it) }, label = { Text(text["Notes"]) },
                    minLines = 4, modifier = Modifier.fillMaxWidth())
            }
        }
    }

    if (pickingDate) {
        // The picker works in UTC midnights; keep the entry's local time of day on the chosen date.
        val local = Instant.ofEpochSecond(draft.date.toLong()).atZone(zone)
        val state = rememberDatePickerState(local.toLocalDate().atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
        DatePickerDialog(
            onDismissRequest = { pickingDate = false },
            confirmButton = {
                TextButton(onClick = {
                    state.selectedDateMillis?.let { millis ->
                        val date = Instant.ofEpochMilli(millis).atZone(ZoneOffset.UTC).toLocalDate()
                        draft = draft.copy(date = local.with(date).toEpochSecond().toDouble())
                    }
                    pickingDate = false
                }) { Text(text["Done"]) }
            },
            dismissButton = { TextButton(onClick = { pickingDate = false }) { Text(text["Cancel"]) } },
        ) { DatePicker(state) }
    }
}
