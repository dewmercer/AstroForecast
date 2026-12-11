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

private val Light = lightColorScheme(
    primary = NavyLight,
    primaryContainer = Color(0xFFDDE1FF),
    onPrimaryContainer = NavyDeep,
)

/** Material 3 with the phone's wallpaper colours on Android 12 and up, the icon's navy before that. */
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
