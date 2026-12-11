package org.davemercer.astroforecast.app.ui

import androidx.compose.runtime.staticCompositionLocalOf
import org.davemercer.astroforecast.viewmodels.SourceStrings
import org.davemercer.astroforecast.viewmodels.Text
import java.util.Locale

/** The catalog text for the screens: `val text = LocalText.current; text["Refresh"]`. */
val LocalText = staticCompositionLocalOf { Text(SourceStrings, Locale.getDefault()) }
