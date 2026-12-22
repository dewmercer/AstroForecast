// android/app/src/main/kotlin/org/davemercer/astroforecast/app/AppGraph.kt
//
// Purpose:
//   The app's single store, log, forecast cache, Open-Meteo client, string lookup and alert scheduler,
//   shared by the screens, the evening worker and the widgets.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app

import android.content.Context
import android.text.format.DateFormat
import org.davemercer.astroforecast.app.alert.WorkAlertScheduler
import org.davemercer.astroforecast.app.widget.WidgetRefreshWorker
import org.davemercer.astroforecast.core.lightpollution.LightPollutionClient
import org.davemercer.astroforecast.core.openmeteo.ForecastCache
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoClient
import org.davemercer.astroforecast.core.openmeteo.UrlConnectionFetcher
import org.davemercer.astroforecast.viewmodels.AppStore
import org.davemercer.astroforecast.viewmodels.AutoBortle
import org.davemercer.astroforecast.viewmodels.DisplayContext
import org.davemercer.astroforecast.viewmodels.LogStore
import org.davemercer.astroforecast.viewmodels.Strings
import org.davemercer.astroforecast.viewmodels.Text
import java.io.File
import java.time.ZoneId

/**
 * The app's single store, cache and client, shared by the screens, the evening worker and the widgets.
 *
 * @param context Any context; the application context is kept.
 */
class AppGraph(context: Context) {
    /** The application context. */
    private val app = context.applicationContext

    /** The places and settings. */
    val store = AppStore(File(app.filesDir, "store").apply { mkdirs() })
    /** The observing log. */
    val log = LogStore(File(app.filesDir, "store"))
    /** The forecast cache, in the app's cache folder. */
    val cache = ForecastCache(File(app.cacheDir, "forecast"))
    /** The Open-Meteo client. */
    val client = OpenMeteoClient(UrlConnectionFetcher(), cache)
    /** Looks up Bortle classes on lightpollutionmap.info; with no key in the build it quietly does nothing. */
    val autoBortle = AutoBortle(store) { LightPollutionClient(BuildConfig.LIGHT_POLLUTION_API_KEY, UrlConnectionFetcher()).bortle(it) }
    /** The text lookup, from the generated string resources. */
    val strings: Strings = ResourceStrings({ app.resources }, app.packageName)
    /** Schedules the evening check. */
    val scheduler = WorkAlertScheduler(app)

    /**
     * The phone's language, 12/24-hour setting and time zone, read now (they can change while the app runs).
     *
     * @return The display context.
     */
    fun display(): DisplayContext =
        DisplayContext(app.resources.configuration.locales[0], DateFormat.is24HourFormat(app), ZoneId.systemDefault())

    /**
     * The text lookup in the phone's language.
     *
     * @return The lookup.
     */
    fun text(): Text = Text(strings, display().locale)

    /**
     * Redraws the Home Screen widgets soon (the app's places, settings or forecast changed).
     *
     */
    fun refreshWidgets() = WidgetRefreshWorker.refreshNow(app)

    companion object {
        /** The graph, once made. */
        @Volatile private var instance: AppGraph? = null

        /**
         * The app's one graph, made on first use.
         *
         * @param context Any context.
         * @return The graph.
         */
        fun of(context: Context): AppGraph =
            instance ?: synchronized(this) { instance ?: AppGraph(context).also { instance = it } }
    }
}
