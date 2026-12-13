// android/app/src/main/kotlin/org/davemercer/astroforecast/app/AstroForecastApplication.kt
//
// Purpose:
//   The Application class, which holds the app graph.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app

import android.app.Application

/** The application: holds the app graph. */
class AstroForecastApplication : Application() {
    /** The app's store, cache, client and scheduler, made on first use. */
    val graph: AppGraph by lazy { AppGraph.of(this) }
}
