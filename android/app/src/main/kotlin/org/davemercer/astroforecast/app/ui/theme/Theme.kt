// android/app/src/main/kotlin/org/davemercer/astroforecast/app/ui/theme/Theme.kt
//
// Purpose:
//   The app's Material 3 theme: dynamic colours on Android 12 and up, the icon's navy before that.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app.ui.theme

import android.os.Build
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext

/** The dark scheme in the icon's navy, before Android 12. */
private val Dark = darkColorScheme(
    primary = StarBlue,
    onPrimary = NavyDeep,
    primaryContainer = NavyLight,
    onPrimaryContainer = Color.White,
    background = NavyDeep,
    surface = NavyDeep,
    surfaceContainer = Navy,
    surfaceContainerLow = Color(0xFF0C1235),
    surfaceContainerHigh = NavyLight,
)

/** The light scheme in the icon's navy, before Android 12. */
private val Light = lightColorScheme(
    primary = NavyLight,
    primaryContainer = Color(0xFFDDE1FF),
    onPrimaryContainer = NavyDeep,
)

/**
 * Material 3 with the phone's wallpaper colours on Android 12 and up, the icon's navy before that.
 *
 * @param dark True for the dark theme; the system's setting by default.
 * @param content The themed content.
 */
@Composable
fun AstroForecastTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val context = LocalContext.current
    val scheme = when {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
        dark -> Dark
        else -> Light
    }
    MaterialTheme(colorScheme = scheme, typography = AppTypography, content = content)
}
