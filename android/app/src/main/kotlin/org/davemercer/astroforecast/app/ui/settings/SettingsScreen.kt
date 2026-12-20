// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/settings/SettingsScreen.kt
//
// Purpose:
//   The Settings screen: units, time display, clock, coordinates, weather model, the Moon, observing,
//   the evening alert, language and reset.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.settings

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import org.davemercer.astroforecast.app.AppViewModel
import org.davemercer.astroforecast.app.ui.LocalText
import org.davemercer.astroforecast.app.ui.openAppSettings
import org.davemercer.astroforecast.viewmodels.SettingsViewModel

/**
 * Units, time display, clock, coordinates, weather model, ignoring the Moon, observing, [alertSection] (the evening
 * alert), the app's language (Android 13+, the system's per-app language page) and Reset Settings.
 *
 * @param model The app's view model.
 * @param onBack Goes back.
 * @param alertSection The evening alert's section; empty by default.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(model: AppViewModel, onBack: () -> Unit, alertSection: @Composable () -> Unit = {}) {
    val text = LocalText.current
    val context = LocalContext.current
    val settings = remember { SettingsViewModel(model.graph.store, model.graph.strings, model.display) }
    val current by model.graph.store.settings.collectAsStateWithLifecycle()

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(text["Settings"]) },
                navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = text["Back"]) } },
            )
        },
    ) { padding ->
        Column(Modifier.padding(padding).fillMaxSize().verticalScroll(rememberScrollState())) {
            SectionHeader(text["Units"])
            ChoiceSetting(text["Temperature"], settings.temperatureOptions, current.temperatureUnit) { settings.temperatureUnit = it }
            ChoiceSetting(text["Speed"], settings.speedOptions, current.speedUnit, note = text["Speed applies to both surface wind and the jet stream."]) {
                settings.speedUnit = it
            }
            ChoiceSetting(text["Coordinates"], settings.coordinateOptions, current.coordinateFormat) { it?.let { v -> settings.coordinateFormat = v } }

            SectionHeader(text["Time"])
            ChoiceSetting(text["Time display"], settings.timeOptions, current.timeDisplay, note = text["Local shows each place’s own time."]) {
                it?.let { v -> settings.timeDisplay = v }
            }
            ChoiceSetting(text["Clock"], settings.clockOptions, current.clock) { settings.clock = it }

            SectionHeader(text["Score"])
            ChoiceSetting(text["Weather model"], settings.weatherModelOptions, current.weatherModel) { it?.let { v -> settings.weatherModel = v } }
            SwitchSetting(text["Ignore the Moon for deep sky"], current.ignoreMoonForDeepSky) { settings.ignoreMoonForDeepSky = it }

            SwitchSetting(
                text["Set Bortle class automatically"], current.autoBortle,
                note = text["Looks up each place’s sky brightness on lightpollutionmap.info. Classes you set yourself are never changed."],
            ) { settings.autoBortle = it }

            ObservingSection(settings, current.nightRating)

            alertSection()

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                SectionHeader(text["Language"])
                LinkSetting(text["Language"]) {
                    try {
                        context.startActivity(
                            Intent(Settings.ACTION_APP_LOCALE_SETTINGS, Uri.fromParts("package", context.packageName, null)),
                        )
                    } catch (e: ActivityNotFoundException) {
                        // Some phones have no per-app language page: the app's own settings page is the nearest.
                        openAppSettings(context)
                    }
                }
            }

            ResetSection {
                settings.resetToDefaults()
                // The alert is off now: cancel its scheduled check.
                model.alert.sync()
            }
        }
    }
}
