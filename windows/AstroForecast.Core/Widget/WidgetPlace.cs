// windows/AstroForecast.Core/Widget/WidgetPlace.cs
//
// Purpose:
//   Resolves which place to show when "same as app" is chosen.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Models;

namespace AstroForecast.Core.Widget;

// Port of Widget/WidgetPlace.swift: "same as app" place resolution, reused by the Windows app.

/// <summary>Which place a widget follows: the app's, the current location, or a saved place.</summary>
public enum WidgetPlaceKind
{
    /// <summary>The place selected in the app.</summary>
    SameAsApp,
    /// <summary>The current location.</summary>
    CurrentLocation,
    /// <summary>One saved place.</summary>
    Saved,
}

/// <summary>Which place a glance surface shows. <c>Id</c> is only meaningful for <c>Saved</c>.</summary>
/// <param name="Kind">Which kind of choice.</param>
/// <param name="Id">The saved place's id; empty otherwise.</param>
public readonly record struct WidgetPlaceChoice(WidgetPlaceKind Kind, Guid Id = default)
{
    /// <summary>The place selected in the app.</summary>
    public static readonly WidgetPlaceChoice SameAsApp = new(WidgetPlaceKind.SameAsApp);
    /// <summary>The device's current location.</summary>
    public static readonly WidgetPlaceChoice CurrentLocation = new(WidgetPlaceKind.CurrentLocation);
    /// <summary>A saved place, by id.</summary>
    /// <param name="id">The place's id.</param>
    /// <returns>The choice of that saved place.</returns>
    public static WidgetPlaceChoice Saved(Guid id) => new(WidgetPlaceKind.Saved, id);
}

/// <summary>Resolves a widget's place choice to a place.</summary>
public static class WidgetPlace
{
    /// <summary>Null only when there are no places at all.</summary>
    /// <param name="choice">The widget's choice.</param>
    /// <param name="current">The current-location place, or null.</param>
    /// <param name="saved">The saved places.</param>
    /// <param name="appSelected">The id of the place selected in the app, or null.</param>
    /// <returns>The place to show; a missing saved place falls back to the app's.</returns>
    public static Place? Resolve(WidgetPlaceChoice choice, Place? current, IReadOnlyList<Place> saved, Guid? appSelected) =>
        choice.Kind switch
        {
            WidgetPlaceKind.SameAsApp => SameAsApp(current, saved, appSelected),
            WidgetPlaceKind.CurrentLocation => current ?? saved.FirstOrDefault(),
            _ => saved.FirstOrDefault(p => p.Id == choice.Id) ?? SameAsApp(current, saved, appSelected),
        };

    /// <summary>The app's selected place, else the current location, else the first saved place.</summary>
    /// <param name="current">The current-location place, or null.</param>
    /// <param name="saved">The saved places.</param>
    /// <param name="appSelected">The app's selected id, or null.</param>
    /// <returns>The place, or null when there are none.</returns>
    private static Place? SameAsApp(Place? current, IReadOnlyList<Place> saved, Guid? appSelected)
    {
        if (appSelected is { } id)
        {
            if (current is not null && current.Id == id) return current;
            if (saved.FirstOrDefault(p => p.Id == id) is { } place) return place;
        }
        return current ?? saved.FirstOrDefault();
    }
}
