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

class MainActivity : ComponentActivity() {
    private lateinit var model: AppViewModel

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

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handle(intent)
    }

    /** Opens the night a widget or notification links to. */
    private fun handle(intent: Intent?) {
        val uri = intent?.data?.toString() ?: return
        NightLink.parse(uri)?.let(model::open)
    }
}
