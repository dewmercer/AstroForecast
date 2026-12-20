// android/viewmodels/src/main/kotlin/org/davemercer/astroforecast/viewmodels/AutoBortle.kt
//
// Purpose:
//   Looks up places' Bortle classes on lightpollutionmap.info when the setting is on, applies them to the app
//   store, and raises one notice when a lookup fails. Port of Places/AutoBortle.swift.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.viewmodels

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.davemercer.astroforecast.core.lightpollution.AutoBortlePolicy
import org.davemercer.astroforecast.core.lightpollution.LightPollutionException
import org.davemercer.astroforecast.core.models.Coordinate
import java.util.UUID

/**
 * Automatic Bortle lookups. A failed lookup leaves the place as it was (a stale automatic class on a moved current
 * location is cleared) and raises [failureNotice] once per run of failures; a missing key or a cancelled lookup is
 * silent.
 *
 * @property store The app store holding the places and settings.
 * @property lookup Looks up the Bortle class (1 to 9) at a coordinate.
 */
class AutoBortle(private val store: AppStore, private val lookup: suspend (Coordinate) -> Int) {
    /** Backs [failureNotice]. */
    private val notice = MutableStateFlow(false)

    /** True while the "couldn't be downloaded" notice should show; cleared by [dismissNotice]. */
    val failureNotice: StateFlow<Boolean> = notice.asStateFlow()

    /** The places being looked up now, so one place is never looked up twice at once. */
    private val inFlight = mutableSetOf<UUID>()

    /** True once a failure has raised the notice, until a lookup succeeds. */
    private var noticeRaised = false

    /**
     * Looks up one place when the policy says it needs it, and applies the result.
     *
     * @param placeId The saved place's or the current location's id.
     * @throws CancellationException When the caller is cancelled (no notice is raised).
     */
    suspend fun update(placeId: UUID) {
        val place = store.place(placeId) ?: return
        if (!AutoBortlePolicy.needsLookup(place, store.settings.value.autoBortle)) return
        synchronized(inFlight) { if (!inFlight.add(placeId)) return }
        try {
            val point = place.coordinate
            try {
                store.applyAutomaticBortle(placeId, lookup(point), point)
                noticeRaised = false
            } catch (e: CancellationException) {
                throw e
            } catch (e: LightPollutionException) {
                if (e.failure == LightPollutionException.Failure.MissingKey) return
                failed(placeId, place.isCurrentLocation && place.bortleIsAutomatic, point)
            } catch (e: Exception) {
                failed(placeId, place.isCurrentLocation && place.bortleIsAutomatic, point)
            }
        } finally {
            synchronized(inFlight) { inFlight.remove(placeId) }
        }
    }

    /** Looks up the current location, then every saved place, as each needs it. */
    suspend fun updateAll() {
        val ids = listOfNotNull(store.current?.id) + store.saved.map { it.id }
        for (id in ids) update(id)
    }

    /** Hides the notice; it shows again only after a lookup has succeeded and a later one fails. */
    fun dismissNotice() {
        notice.value = false
    }

    /**
     * Handles a failed lookup: a stale automatic class on a moved current location is cleared, and the notice is
     * raised once per run of failures.
     *
     * @param id The place's id.
     * @param clearStale True when the place is the current location with an automatic class.
     * @param point Where the lookup was made.
     */
    private fun failed(id: UUID, clearStale: Boolean, point: Coordinate) {
        if (clearStale) store.applyAutomaticBortle(id, null, point)
        if (!noticeRaised) {
            noticeRaised = true
            notice.value = true
        }
    }
}
