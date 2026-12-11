package org.davemercer.astroforecast.app

import android.content.Context
import android.text.format.DateFormat
import org.davemercer.astroforecast.app.alert.WorkAlertScheduler
import org.davemercer.astroforecast.app.widget.WidgetRefreshWorker
import org.davemercer.astroforecast.core.openmeteo.ForecastCache
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoClient
import org.davemercer.astroforecast.core.openmeteo.UrlConnectionFetcher
import org.davemercer.astroforecast.viewmodels.AppStore
import org.davemercer.astroforecast.viewmodels.DisplayContext
import org.davemercer.astroforecast.viewmodels.LogStore
import org.davemercer.astroforecast.viewmodels.Strings
import org.davemercer.astroforecast.viewmodels.Text
import java.io.File
import java.time.ZoneId

/** The app's single store, cache and client, shared by the screens, the evening worker and the widgets. */
class AppGraph(context: Context) {
    private val app = context.applicationContext

    val store = AppStore(File(app.filesDir, "store").apply { mkdirs() })
    val log = LogStore(File(app.filesDir, "store"))
    val cache = ForecastCache(File(app.cacheDir, "forecast"))
    val client = OpenMeteoClient(UrlConnectionFetcher(), cache)
    val strings: Strings = ResourceStrings({ app.resources }, app.packageName)
    val scheduler = WorkAlertScheduler(app)

    /** The phone's language, 12/24-hour setting and time zone, read now (they can change while the app runs). */
    fun display(): DisplayContext =
        DisplayContext(app.resources.configuration.locales[0], DateFormat.is24HourFormat(app), ZoneId.systemDefault())

    fun text(): Text = Text(strings, display().locale)

    /** Redraws the Home Screen widgets soon (the app's places, settings or forecast changed). */
    fun refreshWidgets() = WidgetRefreshWorker.refreshNow(app)

    companion object {
        @Volatile private var instance: AppGraph? = null

        fun of(context: Context): AppGraph =
            instance ?: synchronized(this) { instance ?: AppGraph(context).also { instance = it } }
    }
}
