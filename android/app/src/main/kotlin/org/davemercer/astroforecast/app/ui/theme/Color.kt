// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/theme/Color.kt
//
// Purpose:
//   The rating colours and the app icon's navy and star blue.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.theme

import androidx.compose.ui.graphics.Color

/** The rating colours from the Apple app's RatingDisplay.swift, 1 (Bad) to 5 (Excellent). */
object RatingColors {
    /** Bad: not worth setting up. */
    val bad = Color(red = 1.0f, green = 0.35f, blue = 0.35f)
    /** Poor. */
    val poor = Color(red = 1.0f, green = 0.62f, blue = 0.25f)
    /** Fair. */
    val fair = Color(red = 1.0f, green = 0.85f, blue = 0.3f)
    /** Good. */
    val good = Color(red = 0.45f, green = 0.88f, blue = 0.45f)
    /** Excellent: the best conditions. */
    val excellent = Color(red = 0.35f, green = 0.85f, blue = 1.0f)

    /**
     * A rating's colour.
     *
     * @param rating The rating, 1–5.
     * @return The colour; Excellent's above 4.
     */
    fun of(rating: Int): Color = when (rating) {
        1 -> bad
        2 -> poor
        3 -> fair
        4 -> good
        else -> excellent
    }
}

/** The app icon's navy. */
internal val Navy = Color(0xFF111847)
/** The darker navy, for backgrounds. */
internal val NavyDeep = Color(0xFF070B24)
/** The lighter navy, for surfaces. */
internal val NavyLight = Color(0xFF1C2470)
/** The pale star blue, for accents. */
internal val StarBlue = Color(0xFF9FDCFF)
