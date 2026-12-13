// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/night/HourlyGrid.kt
//
// Purpose:
//   The night detail's hour-by-hour grid of scores, cloud, seeing, transparency, wind, temperature,
//   the Moon and dew.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.night

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.PlainTooltip
import androidx.compose.material3.Text
import androidx.compose.material3.TooltipAnchorPosition
import androidx.compose.material3.TooltipBox
import androidx.compose.material3.TooltipDefaults
import androidx.compose.material3.rememberTooltipState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.clickable
import kotlinx.coroutines.launch
import org.davemercer.astroforecast.app.ui.theme.RatingColors
import org.davemercer.astroforecast.viewmodels.GridCell
import org.davemercer.astroforecast.viewmodels.GridColumn
import org.davemercer.astroforecast.viewmodels.GridRow
import org.davemercer.astroforecast.viewmodels.GridRowKind

/** A row's height at the default font size. */
private val BaseRowHeight: Dp = 30.dp
/** An hour column's width at the default font size. */
private val BaseColumnWidth: Dp = 52.dp

/** Rows and columns grow with the phone's font size so large text still fits. */
private val RowHeight: Dp @Composable get() = BaseRowHeight * LocalDensity.current.fontScale.coerceAtLeast(1f)
/** An hour column's width, grown with the font size. */
private val ColumnWidth: Dp @Composable get() = BaseColumnWidth * LocalDensity.current.fontScale.coerceAtLeast(1f)
/** The twilight hours' blue tint. */
private val Twilight = Color(0xFF3F6FD8)

/**
 * The hour-by-hour grid: row names fixed on the left, one column per hour scrolling sideways. Scores are coloured
 * by rating (best window outlined), cloud and haze shaded by amount, twilight hours tinted blue. The hours the scores
 * were computed from are framed (one frame round each run); with observation windows, a bar runs along the top of
 * the hours in them and the others are dimmed. Tapping a seeing value shows its likely range in arcseconds.
 *
 * @param rows The grid's rows, top to bottom.
 * @param columns The hour columns, in time order.
 * @param modifier The grid's modifier.
 */
@Composable
fun HourlyGrid(rows: List<GridRow>, columns: List<GridColumn>, modifier: Modifier = Modifier) {
    Row(modifier) {
        Column(Modifier.widthIn(max = 132.dp)) {
            rows.forEach { row ->
                Box(Modifier.height(RowHeight).alpha(if (row.isFaded) 0.5f else 1f), contentAlignment = Alignment.CenterStart) {
                    Text(
                        row.title,
                        style = MaterialTheme.typography.labelMedium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(end = 8.dp),
                    )
                }
            }
        }
        Row(Modifier.horizontalScroll(rememberScrollState())) {
            columns.forEach { column ->
                val hour = column.cells.firstOrNull()?.text.orEmpty()
                val frame = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.85f)
                val bar = MaterialTheme.colorScheme.primary
                Column(
                    Modifier
                        .width(ColumnWidth)
                        .background(if (column.isScored) MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f) else Color.Transparent)
                        .background(Twilight.copy(alpha = column.twilightShade.toFloat()), RoundedCornerShape(4.dp))
                        .alpha(if (column.isInWindows) 1f else 0.35f)
                        .drawWithContent {
                            drawContent()
                            if (column.showsWindowBar) drawRect(bar, size = Size(size.width, 3.dp.toPx()))
                            if (column.isScored) {
                                val w = 1.5.dp.toPx()
                                val half = w / 2
                                val left = if (column.framedBefore) 0f else half
                                val right = if (column.framedAfter) size.width else size.width - half
                                drawLine(frame, Offset(left, half), Offset(right, half), w)
                                drawLine(frame, Offset(left, size.height - half), Offset(right, size.height - half), w)
                                if (!column.framedBefore) drawLine(frame, Offset(half, 0f), Offset(half, size.height), w)
                                if (!column.framedAfter) drawLine(frame, Offset(size.width - half, 0f), Offset(size.width - half, size.height), w)
                            }
                        }
                        .semantics { column.accessibilityValue?.let { stateDescription = it } },
                ) {
                    rows.zip(column.cells).forEach { (row, cell) -> Cell(row, cell, hour) }
                }
            }
        }
    }
}

/**
 * One grid cell: its rating colour or shade, framing and window marks; tapping a seeing value shows its range.
 * tooltip.
 *
 * @param row The cell's row.
 * @param cell The cell.
 * @param hour The hour's label, for accessibility.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Cell(row: GridRow, cell: GridCell, hour: String) {
    val label = when {
        row.kind == GridRowKind.Hour -> cell.text
        else -> listOfNotNull(hour, row.title, cell.text.takeIf { it.isNotEmpty() }, cell.tooltip).joinToString(", ")
    }
    val tooltip = cell.tooltip
    val content: @Composable () -> Unit = { CellContent(row, cell) }
    val base = Modifier
        .height(RowHeight)
        .width(ColumnWidth)
        .alpha(if (row.isFaded) 0.5f else 1f)
    if (tooltip == null) {
        Box(base.clearAndSetSemantics {
            contentDescription = label
            if (row.kind == GridRowKind.Hour) heading()
        }, contentAlignment = Alignment.Center) { content() }
    } else {
        val state = rememberTooltipState(isPersistent = true)
        val scope = rememberCoroutineScope()
        TooltipBox(
            positionProvider = TooltipDefaults.rememberTooltipPositionProvider(TooltipAnchorPosition.Above),
            tooltip = { PlainTooltip { Text(tooltip) } },
            state = state,
        ) {
            Box(
                base
                    .clickable { scope.launch { state.show() } }
                    .clearAndSetSemantics {
                        contentDescription = label
                        onClick { scope.launch { state.show() }; true }
                    },
                contentAlignment = Alignment.Center,
            ) { content() }
        }
    }
}

/**
 * What a cell shows: a value, a placeholder or the dew symbol.
 *
 * @param row The cell's row.
 * @param cell The cell.
 */
@Composable
private fun CellContent(row: GridRow, cell: GridCell) {
    val onSurface = MaterialTheme.colorScheme.onSurface
    val rating = cell.rating
    when {
        cell.isDew -> Icon(Icons.Default.WaterDrop, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(16.dp))
        rating != null -> {
            val color = RatingColors.of(rating)
            Box(
                Modifier
                    .fillMaxSize()
                    .padding(2.dp)
                    .background(color.copy(alpha = if (cell.isHighlighted) 0.9f else 0.45f), RoundedCornerShape(4.dp))
                    .then(if (cell.isHighlighted) Modifier.border(2.dp, onSurface, RoundedCornerShape(4.dp)) else Modifier),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    cell.text,
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = if (cell.isHighlighted) FontWeight.Bold else FontWeight.Normal,
                    // A highlighted cell is near-opaque colour (dark text reads on it); others are tinted surface.
                    color = if (cell.isHighlighted) Color.Black else onSurface,
                )
            }
        }
        else -> Box(
            Modifier
                .fillMaxSize()
                .padding(2.dp)
                .background(onSurface.copy(alpha = (cell.shade * 0.5).toFloat()), RoundedCornerShape(4.dp)),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                cell.text,
                style = if (row.kind == GridRowKind.Hour) MaterialTheme.typography.labelLarge else MaterialTheme.typography.labelMedium,
                fontWeight = if (row.kind == GridRowKind.Hour) FontWeight.SemiBold else FontWeight.Normal,
                color = if (cell.isPlaceholder) MaterialTheme.colorScheme.onSurfaceVariant else onSurface,
            )
        }
    }
}
