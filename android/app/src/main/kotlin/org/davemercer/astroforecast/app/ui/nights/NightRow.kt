// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/nights/NightRow.kt
//
// Purpose:
//   A night in the nights list, with its rating dots and score lines.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.nights

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import org.davemercer.astroforecast.app.ui.theme.RatingColors
import org.davemercer.astroforecast.viewmodels.NightCardViewModel
import org.davemercer.astroforecast.viewmodels.ScoreLineViewModel

/**
 * Five dots, filled up to the rating in its colour, read as "4 of 5".
 *
 * @param rating The rating, 1–5.
 * @param label The rating's label, read by accessibility.
 * @param modifier The dots' modifier.
 * @param dot Each dot's size, dp.
 */
@Composable
fun RatingDots(rating: Int, label: String, modifier: Modifier = Modifier, dot: Int = 10) {
    val color = RatingColors.of(rating)
    val outline = MaterialTheme.colorScheme.onSurfaceVariant
    Row(
        modifier.clearAndSetSemantics { contentDescription = label },
        horizontalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        for (index in 1..5) {
            val filled = index <= rating
            Box(
                Modifier
                    .size(dot.dp)
                    .background(if (filled) color else Color.Transparent, CircleShape)
                    .border(1.5.dp, if (filled) color else outline, CircleShape),
            )
        }
    }
}

/**
 * "Planetary ●●●●○ Good", the reason under it, and the best window.
 *
 * @param line The score line.
 * @param modifier Its modifier.
 */
@Composable
fun ScoreLine(line: ScoreLineViewModel, modifier: Modifier = Modifier) {
    Column(modifier.alpha(if (line.isFaded) 0.5f else 1f)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(line.name, style = MaterialTheme.typography.labelLarge, modifier = Modifier.width(96.dp))
            RatingDots(line.rating, line.dotsLabel)
            Spacer(Modifier.width(8.dp))
            Text(line.ratingLabel, style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold)
        }
        Text(line.reason, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        line.bestWindow?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
    }
}

/**
 * One night in the list: its date, darkness, both scores and any caveats. Tapping opens it.
 *
 * @param card The night.
 * @param selected Whether it is the night shown in the two-pane layout.
 * @param dimmed Whether it is dimmed while a refresh runs.
 * @param onOpen Opens the night.
 * @param modifier The row's modifier.
 */
@Composable
fun NightRow(card: NightCardViewModel, selected: Boolean, dimmed: Boolean, onOpen: () -> Unit, modifier: Modifier = Modifier) {
    val colors = if (selected) {
        CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.secondaryContainer)
    } else {
        CardDefaults.cardColors()
    }
    Card(
        colors = colors,
        modifier = modifier
            .fillMaxWidth()
            .alpha(if (dimmed) 0.6f else 1f)
            .then(if (card.hasHours) Modifier.clickable(onClick = onOpen) else Modifier)
            .semantics(mergeDescendants = true) {},
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(card.title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(card.darknessLine, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            card.moonLine?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
            val noHours = card.noHoursText
            if (noHours != null) {
                Text(noHours, style = MaterialTheme.typography.bodyMedium)
            } else {
                ScoreLine(card.planetary)
                ScoreLine(card.deepSky)
            }
            card.lowConfidenceText?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.tertiary)
            }
            card.timeZoneNote?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
        }
    }
}
