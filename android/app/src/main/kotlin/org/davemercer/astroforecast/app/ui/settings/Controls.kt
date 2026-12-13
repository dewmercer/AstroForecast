// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/settings/Controls.kt
//
// Purpose:
//   The settings screens' shared controls: section headers, choices, switches and links.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.settings

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import org.davemercer.astroforecast.app.ui.LocalText
import org.davemercer.astroforecast.viewmodels.Option

/**
 * A section title in a settings list.
 *
 * @param title The section's title.
 */
@Composable
fun SectionHeader(title: String) {
    Text(
        title,
        style = MaterialTheme.typography.titleSmall,
        color = MaterialTheme.colorScheme.primary,
        modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 20.dp, bottom = 4.dp).semantics { heading() },
    )
}

/**
 * A row showing the chosen option; tapping lists them all.
 *
 * @param title The setting's title.
 * @param options The choices.
 * @param selected The value selected.
 * @param note A note under the setting, or null.
 * @param onSelect Called with the value chosen.
 */
@Composable
fun <T> ChoiceSetting(title: String, options: List<Option<T>>, selected: T?, note: String? = null, onSelect: (T?) -> Unit) {
    val text = LocalText.current
    var open by remember { mutableStateOf(false) }
    ListItem(
        modifier = Modifier.clickable { open = true },
        headlineContent = { Text(title) },
        supportingContent = {
            Column {
                Text(options.firstOrNull { it.value == selected }?.label.orEmpty())
                note?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
            }
        },
    )
    if (open) {
        AlertDialog(
            onDismissRequest = { open = false },
            title = { Text(title) },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    options.forEach { option ->
                        ListItem(
                            modifier = Modifier
                                .fillMaxWidth()
                                .selectable(selected = option.value == selected, role = Role.RadioButton) {
                                    onSelect(option.value)
                                    open = false
                                },
                            leadingContent = { RadioButton(selected = option.value == selected, onClick = null) },
                            headlineContent = { Text(option.label) },
                        )
                    }
                }
            },
            confirmButton = { TextButton(onClick = { open = false }) { Text(text["Cancel"]) } },
        )
    }
}

/**
 * An on/off row.
 *
 * @param title The setting's title.
 * @param checked Whether the switch is on.
 * @param note A note under the setting, or null.
 * @param enabled Whether it is enabled; true by default.
 * @param onChange Called with the new state.
 */
@Composable
fun SwitchSetting(title: String, checked: Boolean, note: String? = null, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    ListItem(
        modifier = Modifier.toggleable(checked, enabled = enabled, role = Role.Switch, onValueChange = onChange),
        headlineContent = { Text(title) },
        supportingContent = note?.let { { Text(it) } },
        trailingContent = { Switch(checked = checked, onCheckedChange = null, enabled = enabled) },
    )
}

/**
 * A row that opens something (a link or a system page).
 *
 * @param title The setting's title.
 * @param detail A line under the title, or null.
 * @param onClick Called on a tap.
 */
@Composable
fun LinkSetting(title: String, detail: String? = null, onClick: () -> Unit) {
    ListItem(
        modifier = Modifier.clickable(onClick = onClick),
        headlineContent = { Text(title) },
        supportingContent = detail?.let { { Text(it) } },
    )
}
