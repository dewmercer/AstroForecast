package org.davemercer.astroforecast.app.ui.theme

import androidx.compose.ui.graphics.Color

/** The rating colours from the Apple app's RatingDisplay.swift, 1 (Bad) to 5 (Excellent). */
object RatingColors {
    val bad = Color(red = 1.0f, green = 0.35f, blue = 0.35f)
    val poor = Color(red = 1.0f, green = 0.62f, blue = 0.25f)
    val fair = Color(red = 1.0f, green = 0.85f, blue = 0.3f)
    val good = Color(red = 0.45f, green = 0.88f, blue = 0.45f)
    val excellent = Color(red = 0.35f, green = 0.85f, blue = 1.0f)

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
internal val NavyDeep = Color(0xFF070B24)
internal val NavyLight = Color(0xFF1C2470)
internal val StarBlue = Color(0xFF9FDCFF)
