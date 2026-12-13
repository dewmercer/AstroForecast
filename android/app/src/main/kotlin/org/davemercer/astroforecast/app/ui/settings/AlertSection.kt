// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/settings/AlertSection.kt
//
// Purpose:
//   The evening alert section of Settings, with the notification permission prompt.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.settings

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import org.davemercer.astroforecast.app.AppViewModel
import org.davemercer.astroforecast.app.alert.AlertNotifications
import org.davemercer.astroforecast.app.ui.LocalText
import org.davemercer.astroforecast.app.ui.openAppSettings
import org.davemercer.astroforecast.viewmodels.Formats
import java.time.LocalTime
import java.time.format.DateTimeFormatter

/**
 * The evening alert: on/off (asking for notification permission on Android 13+, and staying off if refused), then
 * its place, score, threshold, time and the best-night option.
 *
 * @param model The app's view model.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AlertSection(model: AppViewModel) {
    val text = LocalText.current
    val context = LocalContext.current
    val alert = model.alert
    val settings by model.graph.store.settings.collectAsStateWithLifecycle()
    val rule = settings.notificationRule
    var denied by remember { mutableStateOf(false) }
    var pickingTime by remember { mutableStateOf(false) }
    val uses12Hour = Formats(text, model.display, settings.clock).uses12Hour

    val askNotifications = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        denied = !granted
        if (granted) alert.enabled = true
    }

    SectionHeader(text["Notifications"])
    SwitchSetting(text["Evening alert"], rule.enabled) { on ->
        denied = false
        when {
            !on -> alert.enabled = false
            AlertNotifications.canPost(context) -> alert.enabled = true
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU -> askNotifications.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
    }
    if (denied || (rule.enabled && !AlertNotifications.canPost(context))) {
        Column(Modifier.padding(horizontal = 16.dp)) {
            Text(
                text["Notifications are off for Astro Forecast. To get the evening alert, allow notifications in Settings."],
                color = MaterialTheme.colorScheme.error,
                style = MaterialTheme.typography.bodyMedium,
            )
            TextButton(onClick = { openAppSettings(context) }) { Text(text["Open app settings"]) }
        }
    }
    if (rule.enabled) {
        ChoiceSetting(text["Place"], alert.placeOptions, rule.placeId) { alert.placeId = it }
        ChoiceSetting(text["Score"], alert.kindOptions, rule.scoreKind) { it?.let { v -> alert.scoreKind = v } }
        ChoiceSetting(text["At least"], alert.thresholdOptions, rule.threshold) { it?.let { v -> alert.threshold = v } }
        LinkSetting(text["Time"], LocalTime.of(rule.hour, rule.minute).format(
            DateTimeFormatter.ofPattern(if (uses12Hour) "h:mm a" else "HH:mm", model.display.locale),
        )) { pickingTime = true }
        SwitchSetting(text["Best night this week"], rule.bestNightOfWeek, note = text["When a night in the coming week beats tonight"]) {
            alert.bestNightOfWeek = it
        }
    }
    Text(
        text["Android may hold the check back to save battery, so the alert can arrive a little after the time you choose."],
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
    )

    if (pickingTime) {
        val state = rememberTimePickerState(rule.hour, rule.minute, is24Hour = !uses12Hour)
        AlertDialog(
            onDismissRequest = { pickingTime = false },
            title = { Text(text["Time"]) },
            text = { TimePicker(state) },
            confirmButton = {
                TextButton(onClick = {
                    alert.setTime(state.hour, state.minute)
                    pickingTime = false
                }) { Text(text["Done"]) }
            },
            dismissButton = { TextButton(onClick = { pickingTime = false }) { Text(text["Cancel"]) } },
        )
    }
}
