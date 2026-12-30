// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/AppScaffold.kt
//
// Purpose:
//   The app's layout and navigation: one screen at a time on a phone, the nights list and the selected
//   night side by side at 840 dp and wider.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui

import android.Manifest
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.delay
import org.davemercer.astroforecast.app.AppViewModel
import org.davemercer.astroforecast.app.Screen
import org.davemercer.astroforecast.app.ui.night.NightDetailScreen
import org.davemercer.astroforecast.app.ui.nights.NightsActions
import org.davemercer.astroforecast.app.ui.nights.NightsScreen
import org.davemercer.astroforecast.app.ui.places.AddPlaceScreen
import org.davemercer.astroforecast.app.ui.places.LocationNoticeScreen
import org.davemercer.astroforecast.app.ui.places.PlacesScreen
import org.davemercer.astroforecast.app.ui.log.LogEntryEditor
import org.davemercer.astroforecast.app.ui.log.LogScreen
import org.davemercer.astroforecast.app.ui.settings.AboutScreen
import org.davemercer.astroforecast.app.ui.settings.AlertSection
import org.davemercer.astroforecast.app.ui.settings.SettingsScreen

/** How often the first night's title is checked against the clock, milliseconds: 15 seconds. */
private const val CLOCK_INTERVAL_MS = 15_000L

/**
 * The app's layout. On a phone, one screen at a time with system back. At 840 dp and wider (tablets, unfolded
 * foldables, landscape on large phones) the nights list and the selected night sit side by side.
 *
 * @param model The app's view model.
 * @param onFinish Leaves the app (back on the main list).
 */
@Composable
fun AppScaffold(model: AppViewModel, onFinish: () -> Unit) {
    val context = LocalContext.current
    val screens by model.screens.collectAsStateWithLifecycle()
    val detail by model.nights.detail.collectAsStateWithLifecycle()
    val selected by model.nights.selectedNight.collectAsStateWithLifecycle()
    val locationNotice by model.places.showsLocationNotice.collectAsStateWithLifecycle()
    val top = screens.last()

    BackHandler(enabled = screens.size > 1) { model.pop() }

    // Location: ask once, on first launch. Read it whenever the app comes to the front and it's allowed, so allowing
    // it in the system's settings (or travelling while the app stays in memory) takes effect on return. Refused, the
    // app explains that places have to be added by hand, and works with saved places.
    // Whether the system's permission prompt is up; kept across rotation, which leaves the prompt open.
    var asking by rememberSaveable { mutableStateOf(false) }
    val askLocation = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        asking = false
        if (!granted) model.places.locationRefused(justAnswered = true)
        model.refreshLocation()
    }
    // On launch, and on every return to the nights: the last place may have been deleted.
    LaunchedEffect(top) {
        if (asking || model.location.hasPermission()) return@LaunchedEffect
        val prefs = context.getSharedPreferences("app", Context.MODE_PRIVATE)
        if (!prefs.getBoolean("askedLocation", false)) {
            prefs.edit().putBoolean("askedLocation", true).apply()
            asking = true
            askLocation.launch(Manifest.permission.ACCESS_COARSE_LOCATION)
        } else if (top == Screen.Nights) {
            model.places.locationRefused()
        }
    }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (model.location.hasPermission()) model.refreshLocation()
    }

    // While the app is in front (and at once on return), so "Tonight" changes to "This Morning" at midnight.
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(lifecycle, model) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            while (true) {
                model.nights.updateForTime()
                delay(CLOCK_INTERVAL_MS)
            }
        }
    }

    val actions = NightsActions(
        onPlaces = { model.push(Screen.Places) },
        onAddPlace = { model.push(Screen.AddPlace) },
        onSettings = { model.push(Screen.Settings) },
        onLog = { model.push(Screen.Log) },
        onAbout = { model.push(Screen.About) },
        onOpenAppSettings = { openAppSettings(context) },
    )

    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val wide = maxWidth >= 840.dp
            val listWidth = maxWidth * 0.4f
            when {
                locationNotice -> LocationNoticeScreen(
                    addsDefaultPlace = model.graph.store.allPlaces.isEmpty(),
                    onContinue = model::continueWithoutLocation,
                )
                top == Screen.Nights || (wide && top == Screen.Night) -> if (wide) {
                    Row(Modifier.fillMaxSize()) {
                        Box(Modifier.width(listWidth).fillMaxHeight()) {
                            NightsScreen(model, onOpenNight = { model.nights.selectNight(it) }, actions = actions, selectedId = selected?.id)
                        }
                        VerticalDivider()
                        Box(Modifier.fillMaxSize()) {
                            detail?.let { NightDetailScreen(it, onBack = null) }
                        }
                    }
                } else {
                    NightsScreen(model, onOpenNight = model::openNight, actions = actions)
                }
                top == Screen.Night -> detail?.let { NightDetailScreen(it, onBack = { model.pop() }) }
                    ?: Placeholder("")
                top == Screen.Places -> PlacesScreen(
                    model,
                    onBack = { model.pop() },
                    onAdd = { model.push(Screen.AddPlace) },
                    onOpenAppSettings = { openAppSettings(context) },
                )
                top == Screen.AddPlace -> AddPlaceScreen(model, onBack = { model.pop() }, onAdded = { model.home() })
                top == Screen.Settings -> SettingsScreen(model, onBack = { model.pop() }, alertSection = { AlertSection(model) })
                top == Screen.About -> AboutScreen(onBack = { model.pop() })
                top == Screen.Log -> LogScreen(model, onBack = { model.pop() })
                top == Screen.LogEditor -> model.editing?.let { LogEntryEditor(model, it, onDone = { model.pop() }) } ?: Placeholder("")
                else -> Placeholder(top.name)
            }
        }
    }
}

/**
 * A screen's name, centred, for a screen not yet built.
 *
 * @param name The text shown.
 */
@Composable
private fun Placeholder(name: String) {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Text(name) }
}

/**
 * The system's page for this app, where location (and later notifications) can be allowed.
 *
 * @param context Any context.
 */
fun openAppSettings(context: Context) {
    context.startActivity(
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
    )
}
