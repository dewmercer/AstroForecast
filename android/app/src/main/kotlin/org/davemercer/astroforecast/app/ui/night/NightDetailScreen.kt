// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/night/NightDetailScreen.kt
//
// Purpose:
//   The night detail screen: header lines, both scores, the hourly grid and its legend, and What's up.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.night

import androidx.compose.material.icons.filled.Share
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.launch
import org.davemercer.astroforecast.app.share.ShareNight
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Brightness2
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import org.davemercer.astroforecast.app.ui.LocalText
import org.davemercer.astroforecast.app.ui.nights.ScoreLine
import org.davemercer.astroforecast.viewmodels.NightDetailViewModel
import org.davemercer.astroforecast.viewmodels.SkyLine
import org.davemercer.astroforecast.viewmodels.SkyLineKind

/**
 * One night in full: darkness and Moon, both scores with their reasons and best windows, the hourly grid with its
 * legend, and What's up. [onBack] is null in the two-pane layout, where the list stays beside it.
 *
 * @param detail The night detail's view model.
 * @param onBack Goes back, or null in the two-pane layout.
 * @param actions The top bar's actions; none by default.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NightDetailScreen(
    detail: NightDetailViewModel,
    onBack: (() -> Unit)?,
    actions: @Composable () -> Unit = {},
) {
    val text = LocalText.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val background = MaterialTheme.colorScheme.background
    // The night's scores and grid, recorded as they're drawn, for the shared picture.
    val picture = rememberGraphicsLayer()
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(detail.title) },
                navigationIcon = {
                    if (onBack != null) {
                        IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = text["Back"]) }
                    }
                },
                actions = {
                    actions()
                    detail.shareText?.let { shareText ->
                        IconButton(onClick = {
                            scope.launch {
                                val image = runCatching { picture.toImageBitmap().asAndroidBitmap() }.getOrNull()
                                ShareNight.share(context, shareText, image)
                            }
                        }) { Icon(Icons.Default.Share, contentDescription = text["Share"]) }
                    }
                },
            )
        },
    ) { padding ->
        Column(
            Modifier
                .padding(padding)
                .fillMaxSize()
                .verticalScroll(rememberScrollState()),
        ) { Column(
            Modifier
                .drawWithContent {
                    picture.record {
                        drawRect(background)
                        this@drawWithContent.drawContent()
                    }
                    drawLayer(picture)
                }
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(detail.darknessLine, style = MaterialTheme.typography.bodyMedium)
                Text(detail.moonLine, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            ScoreLine(detail.planetary)
            ScoreLine(detail.deepSky)
            detail.lowConfidenceText?.let {
                Text(it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.tertiary)
            }
            detail.timeZoneNote?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            HorizontalDivider()
            HourlyGrid(detail.rows, detail.columns)
            (detail.legend + listOfNotNull(detail.windowLegend, detail.twilightLegend, detail.dewLegend)).forEach {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            detail.skyHeading?.let { heading ->
                HorizontalDivider()
                WhatsUp(heading, detail.sky)
            }
        } }
    }
}

/**
 * "What's up": eclipses, planets, meteor showers and deep-sky objects for the night.
 *
 * @param heading The section's heading.
 * @param lines The lines, each with its symbol.
 */
@Composable
fun WhatsUp(heading: String, lines: List<SkyLine>) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            heading,
            style = MaterialTheme.typography.titleMedium,
            fontWeight = FontWeight.SemiBold,
            modifier = Modifier.semantics { heading() },
        )
        lines.forEach { line ->
            Row(verticalAlignment = Alignment.Top) {
                Icon(
                    when (line.kind) {
                        SkyLineKind.Eclipse -> Icons.Default.Brightness2
                        SkyLineKind.Planet -> Icons.Default.Public
                        SkyLineKind.Shower -> Icons.Default.AutoAwesome
                        SkyLineKind.DeepSky -> Icons.Default.Star
                        SkyLineKind.Nothing -> Icons.Default.Visibility
                    },
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(18.dp),
                )
                Text(line.text, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(start = 8.dp).weight(1f))
            }
        }
    }
}
