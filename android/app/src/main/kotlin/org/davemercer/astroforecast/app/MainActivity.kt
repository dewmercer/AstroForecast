// android/app/src/main/kotlin/org/davemercer/astroforecast/app/MainActivity.kt
//
// Purpose:
//   The app's single activity: sets up the theme and the Compose screens, and opens nights linked from
//   widgets and notifications.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.CompositionLocalProvider
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import org.davemercer.astroforecast.app.location.LocationProvider
import org.davemercer.astroforecast.app.ui.AppScaffold
import org.davemercer.astroforecast.app.ui.LocalText
import org.davemercer.astroforecast.app.ui.theme.AstroForecastTheme
import org.davemercer.astroforecast.core.widget.NightLink
import org.davemercer.astroforecast.viewmodels.Text

/** The app's single activity: the Compose screens, opened from the launcher, a widget or a notification. */
class MainActivity : ComponentActivity() {
    /** The app's view model, kept across configuration changes. */
    private lateinit var model: AppViewModel

    /**
     * Sets up the view model and the Compose content, and opens a linked night on first launch.
     *
     * @param savedInstanceState The saved state, or null on a fresh launch.
     */
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val graph = AppGraph.of(this)
        val display = graph.display()
        // One view model per language and 12/24-hour setting: the night text is built in them.
        val factory = viewModelFactory { initializer { AppViewModel(graph, display, LocationProvider(this@MainActivity)) } }
        model = ViewModelProvider(this, factory)["app-${display.locale.toLanguageTag()}-${display.is24HourDevice}", AppViewModel::class.java]
        if (savedInstanceState == null) handle(intent)
        setContent {
            AstroForecastTheme {
                CompositionLocalProvider(LocalText provides Text(graph.strings, display.locale)) {
                    AppScaffold(model, onFinish = ::finish)
                }
            }
        }
    }

    /**
     * Opens the night a new intent links to, when the activity is already running.
     *
     * @param intent The new intent.
     */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handle(intent)
    }

    /**
     * Opens the night a widget or notification links to.
     *
     * @param intent The intent, or null.
     */
    private fun handle(intent: Intent?) {
        val uri = intent?.data?.toString() ?: return
        NightLink.parse(uri)?.let(model::open)
    }
}
