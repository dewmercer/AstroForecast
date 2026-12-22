// android/app/src/main/kotlin/org/davemercer/astroforecast/app/location/LocationProvider.kt
//
// Purpose:
//   The phone's approximate location from the platform LocationManager (no Google Play services).
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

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
import kotlin.coroutines.cancellation.CancellationException
import kotlin.coroutines.resume

/**
 * The phone's approximate location (coarse permission only), from the platform LocationManager: no Google Play
 * services. A fresh fix where the platform offers one (Android 11+), else the last known one; 15 s at most. The
 * view model rounds it to 2 decimal places (about 1 km) before storing it.
 *
 * @param context Any context; the application context is kept.
 */
class LocationProvider(context: Context) : LocationService {
    /** The application context. */
    private val app = context.applicationContext
    /** The platform location manager, or null when there is none. */
    private val manager = app.getSystemService(LocationManager::class.java)

    /**
     * Whether coarse location is allowed.
     *
     * @return True when it is.
     */
    fun hasPermission(): Boolean =
        ContextCompat.checkSelfPermission(app, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    /**
     * Reads a fix: a fresh one within 15 seconds, else the last known one.
     *
     * @return The fix, or Denied (no permission) or Unavailable (location off or no fix).
     * @throws CancellationException When the caller is cancelled.
     */
    override suspend fun locate(): LocationFix {
        if (!hasPermission()) return LocationFix(LocationStatus.Denied)
        if (manager == null || !LocationManagerCompat.isLocationEnabled(manager)) return LocationFix(LocationStatus.Unavailable)
        val fresh = try {
            withTimeoutOrNull(15_000) { current() }
        } catch (e: CancellationException) {
            throw e
        } catch (e: RuntimeException) {
            null
        }
        val location = fresh ?: lastKnown()
        return location?.let { LocationFix(LocationStatus.Found, it.latitude, it.longitude) } ?: LocationFix(LocationStatus.Unavailable)
    }

    /**
     * A fresh fix from whichever enabled provider answers first (fused, network or GPS): phones without Google's
     * fused provider, or without network location, still get one.
     *
     * @return The fix, or null when no provider answered.
     */
    @SuppressLint("MissingPermission") // checked in locate()
    private suspend fun current(): Location? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return null
        val providers = manager.getProviders(true).filter { it != LocationManager.PASSIVE_PROVIDER }
        if (providers.isEmpty()) return null
        return suspendCancellableCoroutine { continuation ->
            val signals = providers.map { CancellationSignal() }
            var remaining = providers.size
            /** Cancels every provider's request. */
            fun cancelAll() = signals.forEach { it.cancel() }
            continuation.invokeOnCancellation { cancelAll() }
            providers.forEachIndexed { i, provider ->
                /**
                 * Takes one provider's answer: the first fix wins, and null is the answer once every provider has failed.
                 *
                 * @param location The provider's fix, or null when it has none.
                 */
                fun answer(location: Location?) {
                    if (!continuation.isActive) return
                    remaining--
                    if (location != null) {
                        cancelAll()
                        continuation.resume(location)
                    } else if (remaining == 0) {
                        continuation.resume(null)
                    }
                }
                try {
                    manager.getCurrentLocation(provider, signals[i], app.mainExecutor) { answer(it) }
                } catch (e: RuntimeException) {
                    // A provider this phone won't serve with coarse permission (or one that just went away): it
                    // counts as no answer, so the others, and then the last known fix, still get their turn.
                    answer(null)
                }
            }
        }
    }

    /**
     * The newest last-known fix from the enabled providers.
     *
     * @return The fix, or null when there is none.
     */
    @SuppressLint("MissingPermission") // checked in locate()
    private suspend fun lastKnown(): Location? = withContext(Dispatchers.IO) {
        manager.getProviders(true).mapNotNull { runCatching { manager.getLastKnownLocation(it) }.getOrNull() }.maxByOrNull { it.time }
    }
}
