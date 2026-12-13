// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/settings/ObservingSection.kt
//
// Purpose:
//   The Observing section of Settings (observation windows, twilight, consecutive hours) and the Reset
//   Settings section.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.settings

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import org.davemercer.astroforecast.app.ui.LocalText
import org.davemercer.astroforecast.core.forecast.NightRatingOptions
import org.davemercer.astroforecast.viewmodels.Option
import org.davemercer.astroforecast.viewmodels.SettingsViewModel

/**
 * How the user observes: up to two observation windows (a start and end hour each, with a delete button), ignoring
 * twilight and the number of consecutive hours a night is scored by. [rating] is the saved options, so the section
 * recomposes when they change.
 *
 * @param settings The settings view model.
 * @param rating The saved night rating options.
 */
@Composable
fun ObservingSection(settings: SettingsViewModel, rating: NightRatingOptions) {
    val text = LocalText.current
    SectionHeader(text["Observing"])
    if (rating.windows.isEmpty()) {
        ListItem(headlineContent = { Text(text["Observation windows"]) }, supportingContent = { Text(text["All night"]) })
    }
    rating.windows.forEachIndexed { index, window ->
        ListItem(
            headlineContent = { Text(settings.windowLabel(index)) },
            supportingContent = {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    HourChoice(text["Start"], settings.startHourOptions, window.startHour) { settings.setObservationWindow(index, startHour = it) }
                    Text("–")
                    HourChoice(text["End"], settings.endHourOptions, window.endHour) { settings.setObservationWindow(index, endHour = it) }
                }
            },
            trailingContent = {
                IconButton(onClick = { settings.removeObservationWindow(index) }) {
                    Icon(Icons.Default.Delete, contentDescription = text["Remove observation window"])
                }
            },
        )
    }
    if (rating.windows.size < NightRatingOptions.MAXIMUM_WINDOWS) {
        LinkSetting(text["Add observation window"]) { settings.addObservationWindow() }
    }
    SwitchSetting(text["Ignore twilight"], rating.ignoreTwilight) { settings.ignoreTwilight = it }
    ListItem(
        headlineContent = { Text(text["Consecutive hours"]) },
        trailingContent = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                TextButton(
                    onClick = { settings.consecutiveHours = rating.consecutiveHours - 1 },
                    enabled = rating.consecutiveHours > NightRatingOptions.MINIMUM_CONSECUTIVE_HOURS,
                ) { Text("−", style = MaterialTheme.typography.titleLarge) }
                Text(rating.consecutiveHours.toString(), style = MaterialTheme.typography.titleMedium)
                TextButton(
                    onClick = { settings.consecutiveHours = rating.consecutiveHours + 1 },
                    enabled = rating.consecutiveHours < NightRatingOptions.MAXIMUM_CONSECUTIVE_HOURS,
                ) { Text("+", style = MaterialTheme.typography.titleLarge) }
            }
        },
    )
    Text(
        text["Nights are rated only within your windows, in each place’s own time, or all night without one. Ignoring twilight leaves out hours before full dark. With more than one consecutive hour, a night is rated by its best run of that many hours, and a window shorter than that is skipped."],
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
    )
}

/**
 * An hour shown as a button; tapping lists the hours to choose from.
 *
 * @param name The hour's name, for accessibility (e.g. "Start").
 * @param options The hours to choose from.
 * @param selected The hour selected.
 * @param onSelect Called with the hour chosen.
 */
@Composable
private fun HourChoice(name: String, options: List<Option<Int>>, selected: Int, onSelect: (Int) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val label = options.firstOrNull { it.value == selected }?.label.orEmpty()
    Box {
        TextButton(onClick = { open = true }, modifier = Modifier.semantics { contentDescription = "$name $label" }) { Text(label) }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            options.forEach { option ->
                DropdownMenuItem(
                    text = { Text(option.label) },
                    onClick = {
                        open = false
                        option.value?.let(onSelect)
                    },
                )
            }
        }
    }
}

/**
 * Reset Settings, after a confirmation. [onReset] puts the settings back and re-syncs the alert.
 *
 * @param onReset Puts the settings back to their defaults.
 */
@Composable
fun ResetSection(onReset: () -> Unit) {
    val text = LocalText.current
    var confirming by remember { mutableStateOf(false) }
    SectionHeader(text["Reset Settings"])
    LinkSetting(text["Reset Settings"], text["Your places and observing log are kept."]) { confirming = true }
    if (confirming) {
        AlertDialog(
            onDismissRequest = { confirming = false },
            title = { Text(text["Reset all settings to their defaults?"]) },
            confirmButton = {
                TextButton(onClick = {
                    confirming = false
                    onReset()
                }) { Text(text["Reset Settings"], color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton(onClick = { confirming = false }) { Text(text["Cancel"]) } },
        )
    }
}
