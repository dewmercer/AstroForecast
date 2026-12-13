// android/app/src/main/kotlin/org/davemercer/astroforecast/app/widget/WidgetConfigActivity.kt
//
// Purpose:
//   The widget configuration screen, where a widget's place is chosen.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.widget

import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ListItem
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import org.davemercer.astroforecast.app.AppGraph
import org.davemercer.astroforecast.app.ui.LocalText
import org.davemercer.astroforecast.app.ui.theme.AstroForecastTheme
import org.davemercer.astroforecast.core.widget.WidgetPlaceChoice
import org.davemercer.astroforecast.viewmodels.Option

/** Chooses a widget's place: the app's place (it follows the app), the current location, or a saved place. */
class WidgetConfigActivity : ComponentActivity() {
    /**
     * Lists the place choices; backing out keeps "Same as app". An invalid widget id finishes at once.
     *
     * @param savedInstanceState The saved state, or null on a fresh launch.
     */
    @OptIn(ExperimentalMaterial3Api::class)
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val appWidgetId = intent?.extras?.getInt(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
            ?: AppWidgetManager.INVALID_APPWIDGET_ID
        // Backing out leaves the widget on "Same as app".
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId))
        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }
        val graph = AppGraph.of(this)
        val text = graph.text()
        val options = listOf<Option<WidgetPlaceChoice>>(
            Option(text["Same as app"], WidgetPlaceChoice.SameAsApp),
            Option(text["Current location"], WidgetPlaceChoice.CurrentLocation),
        ) + graph.store.saved.map { Option(it.name, WidgetPlaceChoice.Saved(it.id)) }
        val current = WidgetData.choice(this, appWidgetId)

        setContent {
            AstroForecastTheme {
                CompositionLocalProvider(LocalText provides text) {
                    Scaffold(topBar = { TopAppBar(title = { Text(text["Place"]) }) }) { padding ->
                        LazyColumn(Modifier.padding(padding).fillMaxSize()) {
                            items(options) { option ->
                                val choice = option.value ?: return@items
                                ListItem(
                                    modifier = Modifier.selectable(selected = choice == current, role = Role.RadioButton) { choose(appWidgetId, choice) },
                                    leadingContent = { RadioButton(selected = choice == current, onClick = null) },
                                    headlineContent = { Text(option.label) },
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    /**
     * Saves the choice, redraws the widgets and finishes.
     *
     * @param appWidgetId The widget's id.
     * @param choice The place chosen.
     */
    private fun choose(appWidgetId: Int, choice: WidgetPlaceChoice) {
        WidgetData.setChoice(this, appWidgetId, choice)
        lifecycleScope.launch {
            WidgetUpdates.refreshAll(this@WidgetConfigActivity)
            finish()
        }
    }
}
