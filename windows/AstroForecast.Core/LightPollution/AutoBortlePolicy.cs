// windows/AstroForecast.Core/LightPollution/AutoBortlePolicy.cs
//
// Purpose:
//   The rules for automatic Bortle classes: when a place needs a lookup and how a result is applied without
//   ever replacing a class the user set. Port of LightPollution/AutoBortlePolicy.swift.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Models;

namespace AstroForecast.Core.LightPollution;

/// <summary>When a place needs an automatic Bortle lookup, and how its result is applied.</summary>
public static class AutoBortlePolicy
{
    /// <summary>How far, in kilometres, the current location moves from its last lookup before it is looked up again.</summary>
    public const double MoveThresholdKilometres = 10.0;

    /// <summary>
    /// Whether a place should be looked up now. Never with the setting off or when the user set the class; always
    /// when there is no class; for the current location, once it has moved the threshold from its last lookup.
    /// </summary>
    /// <param name="place">The place.</param>
    /// <param name="settingOn">The "set Bortle class automatically" setting.</param>
    /// <returns>True when a lookup is due.</returns>
    public static bool NeedsLookup(Place place, bool settingOn)
    {
        if (!settingOn) return false;
        if (place.Bortle is not null && !place.BortleIsAutomatic) return false;
        if (place.Bortle is null) return true;
        if (!place.IsCurrentLocation) return false;
        return place.BortlePulledAt is not { } pulledAt || place.Coordinate.DistanceKilometres(pulledAt) >= MoveThresholdKilometres;
    }

    /// <summary>
    /// The place with a lookup result applied. A class the user set is left alone; a null result clears an automatic class.
    /// </summary>
    /// <param name="bortle">The looked-up class (1 to 9), or null to clear an automatic class.</param>
    /// <param name="pulledAt">Where it was looked up.</param>
    /// <param name="place">The place.</param>
    /// <returns>The updated place.</returns>
    public static Place Applying(int? bortle, Coordinate pulledAt, Place place)
    {
        if (place.Bortle is not null && !place.BortleIsAutomatic) return place;
        return place with { Bortle = bortle, BortleIsAutomatic = bortle is not null, BortlePulledAt = bortle is null ? null : pulledAt };
    }
}
