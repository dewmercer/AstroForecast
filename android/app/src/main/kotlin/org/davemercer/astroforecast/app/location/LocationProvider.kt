package org.davemercer.astroforecast.app.location

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.CancellationSignal
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.davemercer.astroforecast.viewmodels.LocationFix
import org.davemercer.astroforecast.viewmodels.LocationService
import org.davemercer.astroforecast.viewmodels.LocationStatus
import kotlin.coroutines.resume

/**
 * The phone's approximate location (coarse permission only), from the platform LocationManager: no Google Play
 * services. A fresh fix where the platform offers one (Android 11+), else the last known one; 15 s at most. The
 * view model rounds it to 2 decimal places (about 1 km) before storing it.
 */
class LocationProvider(context: Context) : LocationService {
    private val app = context.applicationContext
    private val manager = app.getSystemService(LocationManager::class.java)

    fun hasPermission(): Boolean =
        ContextCompat.checkSelfPermission(app, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    override suspend fun locate(): LocationFix {
        if (!hasPermission()) return LocationFix(LocationStatus.Denied)
        if (manager == null || !LocationManagerCompat.isLocationEnabled(manager)) return LocationFix(LocationStatus.Unavailable)
        val location = withTimeoutOrNull(15_000) { current() } ?: lastKnown()
        return location?.let { LocationFix(LocationStatus.Found, it.latitude, it.longitude) } ?: LocationFix(LocationStatus.Unavailable)
    }

    /**
     * A fresh fix from whichever enabled provider answers first (fused, network or GPS): phones without Google's
     * fused provider, or without network location, still get one.
     */
    @SuppressLint("MissingPermission") // checked in locate()
    private suspend fun current(): Location? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return null
        val providers = manager.getProviders(true).filter { it != LocationManager.PASSIVE_PROVIDER }
        if (providers.isEmpty()) return null
        return suspendCancellableCoroutine { continuation ->
            val signals = providers.map { CancellationSignal() }
            var remaining = providers.size
            fun cancelAll() = signals.forEach { it.cancel() }
            continuation.invokeOnCancellation { cancelAll() }
            providers.forEachIndexed { i, provider ->
                manager.getCurrentLocation(provider, signals[i], app.mainExecutor) { location ->
                    if (!continuation.isActive) return@getCurrentLocation
                    remaining--
                    if (location != null) {
                        cancelAll()
                        continuation.resume(location)
                    } else if (remaining == 0) {
                        continuation.resume(null)
                    }
                }
            }
        }
    }

    @SuppressLint("MissingPermission") // checked in locate()
    private suspend fun lastKnown(): Location? = withContext(Dispatchers.IO) {
        manager.getProviders(true).mapNotNull { runCatching { manager.getLastKnownLocation(it) }.getOrNull() }.maxByOrNull { it.time }
    }
}
