// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/places/LocationNoticeScreen.kt
//
// Purpose:
//   The screen shown when location access was refused: places have to be added by hand.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.places

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import org.davemercer.astroforecast.app.ui.LocalText

/**
 * Explains that, without location access, places have to be added by hand. Continue goes on to the app.
 *
 * @param addsDefaultPlace Whether Continue adds Rome, because there are no places.
 * @param onContinue Runs when Continue is pressed.
 */
@Composable
fun LocationNoticeScreen(addsDefaultPlace: Boolean, onContinue: () -> Unit) {
    val text = LocalText.current
    Column(
        Modifier.fillMaxSize().safeDrawingPadding().padding(32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        // The explanation scrolls when large text doesn't fit; the button stays in view.
        Column(
            Modifier.weight(1f).widthIn(max = 480.dp).verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(text["Add your own places"], style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
            Text(
                text["You didn’t allow location access, so you need to add the places you want forecasts for yourself. Use the place menu at the top of the screen."],
                textAlign = TextAlign.Center,
            )
            if (addsDefaultPlace) {
                Text(text["To get you started, Rome, Italy will be added to your places."], textAlign = TextAlign.Center)
            }
            Text(
                text["Location access is off. You can turn it on in Settings."],
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
            )
        }
        Button(onClick = onContinue, modifier = Modifier.padding(top = 24.dp).widthIn(max = 360.dp).fillMaxWidth()) {
            Text(text["Continue"])
        }
    }
}
