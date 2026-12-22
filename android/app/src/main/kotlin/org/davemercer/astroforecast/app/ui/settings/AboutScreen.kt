// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/settings/AboutScreen.kt
//
// Purpose:
//   The About screen: the version, how the scores work, the source link and credits.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.settings

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import org.davemercer.astroforecast.app.BuildConfig
import org.davemercer.astroforecast.app.Credits
import org.davemercer.astroforecast.app.ui.LocalText

/** The source code's web page. */
private const val SOURCE = "https://github.com/dewmercer/AstroForecast"

/**
 * Version, how the scores work, data sources, the open-source libraries the app ships, privacy and source.
 *
 * @param onBack Goes back.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AboutScreen(onBack: () -> Unit) {
    val text = LocalText.current
    val context = LocalContext.current
    /**
     * Opens a web page in the browser.
     *
     * @param url The page's address.
     */
    fun open(url: String) = context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(text["About Astro Forecast"]) },
                navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = text["Back"]) } },
            )
        },
    ) { padding ->
        Column(Modifier.padding(padding).fillMaxSize().verticalScroll(rememberScrollState())) {
            ListItem(
                headlineContent = { Text(text["Version"]) },
                supportingContent = { Text(text.t("%@ (build %@)", BuildConfig.VERSION_NAME, BuildConfig.VERSION_CODE.toString())) },
            )

            SectionHeader(text["What it does and how"])
            Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                listOf(
                    text["Astro Forecast gives each night two scores from 1 (Bad) to 5 (Excellent). Planetary is about steadiness, the “seeing” that sharpens planets, the Moon and double stars. Deep sky is about clouds, smoke and haze, transparency and darkness, including how bright the Moon is and how long it is up. You can tell deep sky to ignore the Moon in Settings."],
                    text["Seeing is estimated from the jet-stream speed, the wind shear between altitude layers, how the temperature is layered, and the surface wind. Stronger winds and shear mean more turbulent air."],
                    text["Each score comes with a best window: the longest stretch of the night at or near its best, so a clear spell before dawn isn’t hidden by a cloudy evening."],
                    text["Forecasts get less certain further ahead. From the fourth night on they are faded and marked low confidence."],
                    text["These scores are a forecast heuristic, not a measurement. Use them to decide whether a night is worth setting up for, then trust what you see at the eyepiece."],
                ).forEach { Text(it, style = MaterialTheme.typography.bodyMedium) }
            }

            SectionHeader(text["Data sources"])
            LinkSetting(text["Weather data by Open-Meteo.com"], text["Licensed under CC BY 4.0"]) { open("https://open-meteo.com/") }
            LinkSetting(text["Air quality: contains modified Copernicus Atmosphere Monitoring Service information, via the Open-Meteo Air Quality API."]) {
                open("https://open-meteo.com/en/docs/air-quality-api")
            }
            LinkSetting(text["Place search: Open-Meteo Geocoding API, based on GeoNames data, CC BY 4.0."], "geonames.org") { open("https://www.geonames.org/") }
            LinkSetting(
                text["Light pollution: sky brightness from the World Atlas of Artificial Night Sky Brightness (Falchi et al., 2016), via lightpollutionmap.info."],
                "lightpollutionmap.info",
            ) { open("https://www.lightpollutionmap.info/") }
            ListItem(headlineContent = { Text(text["Sun and Moon positions computed with algorithms from Jean Meeus, Astronomical Algorithms."]) })
            ListItem(headlineContent = { Text(text["Planet positions computed from approximate orbital elements by NASA’s Jet Propulsion Laboratory (JPL)."]) })
            ListItem(headlineContent = { Text(text["Meteor shower dates and rates based on the International Meteor Organization (IMO) calendar."]) })

            SectionHeader(text["Open-source libraries"])
            Credits.libraries.forEach { credit ->
                LinkSetting(credit.name, credit.owner + " · " + if (credit.license == "Apache License 2.0") text["Licensed under the Apache License 2.0"] else credit.license) {
                    open(credit.url)
                }
            }

            SectionHeader(text["Source code"])
            LinkSetting(text["Privacy statement"]) { open("$SOURCE/blob/main/PRIVACY.md") }
            LinkSetting(text["Source code"], text["Open source under the MIT License"]) { open(SOURCE) }
        }
    }
}
