package org.davemercer.astroforecast.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.lifecycle.viewmodel.compose.viewModel
import org.davemercer.astroforecast.app.ui.LocalText
import org.davemercer.astroforecast.app.ui.nights.NightsScreen
import org.davemercer.astroforecast.app.ui.theme.AstroForecastTheme
import org.davemercer.astroforecast.viewmodels.Text

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val graph = AppGraph.of(this)
        setContent {
            val display = remember { graph.display() }
            val model: AppViewModel = viewModel(key = "app-${display.locale.toLanguageTag()}-${display.is24HourDevice}") {
                AppViewModel(graph, display)
            }
            AstroForecastTheme {
                CompositionLocalProvider(LocalText provides Text(graph.strings, display.locale)) {
                    NightsScreen(model, onOpenNight = { model.nights.selectNight(it) })
                }
            }
        }
    }
}
