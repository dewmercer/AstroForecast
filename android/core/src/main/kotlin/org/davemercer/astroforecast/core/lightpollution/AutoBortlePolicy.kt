// android/core/src/main/kotlin/org/davemercer/astroforecast/core/lightpollution/AutoBortlePolicy.kt
//
// Purpose:
//   The rules for automatic Bortle classes: when a place needs a lookup and how a result is applied without
//   ever replacing a class the user set. Port of LightPollution/AutoBortlePolicy.swift.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.core.lightpollution

import org.davemercer.astroforecast.core.models.Coordinate
import org.davemercer.astroforecast.core.models.Place

/** When a place needs an automatic Bortle lookup, and how its result is applied. */
object AutoBortlePolicy {
    /** How far, in kilometres, the current location moves from its last lookup before it is looked up again. */
    const val MOVE_THRESHOLD_KILOMETRES = 10.0

    /**
     * Whether a place should be looked up now. Never with the setting off or when the user set the class; always
     * when there is no class; for the current location, once it has moved the threshold from its last lookup.
     *
     * @param place The place.
     * @param settingOn The "set Bortle class automatically" setting.
     * @return True when a lookup is due.
     */
    fun needsLookup(place: Place, settingOn: Boolean): Boolean {
        if (!settingOn) return false
        if (place.bortle != null && !place.bortleIsAutomatic) return false
        if (place.bortle == null) return true
        if (!place.isCurrentLocation) return false
        val pulledAt = place.bortlePulledAt ?: return true
        return place.coordinate.distanceKilometres(pulledAt) >= MOVE_THRESHOLD_KILOMETRES
    }

    /**
     * The place with a lookup result applied. A class the user set is left alone; a null result clears an
     * automatic class.
     *
     * @param bortle The looked-up class (1 to 9), or null to clear an automatic class.
     * @param pulledAt Where it was looked up.
     * @param place The place.
     * @return The updated place.
     */
    fun applying(bortle: Int?, pulledAt: Coordinate, place: Place): Place {
        if (place.bortle != null && !place.bortleIsAutomatic) return place
        return place.copy(bortle = bortle, bortleIsAutomatic = bortle != null, bortlePulledAt = if (bortle == null) null else pulledAt)
    }
}
