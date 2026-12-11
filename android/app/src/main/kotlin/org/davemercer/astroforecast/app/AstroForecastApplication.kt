package org.davemercer.astroforecast.app

import android.app.Application

class AstroForecastApplication : Application() {
    val graph: AppGraph by lazy { AppGraph.of(this) }
}
