using AstroForecast.Core.Models;

namespace AstroForecast.Core.Widget;

// Port of Widget/WidgetPlace.swift: "same as app" place resolution, reused by the Windows app.

public enum WidgetPlaceKind { SameAsApp, CurrentLocation, Saved }

/// Which place a glance surface shows. `Id` is only meaningful for `Saved`.
public readonly record struct WidgetPlaceChoice(WidgetPlaceKind Kind, Guid Id = default)
{
    public static readonly WidgetPlaceChoice SameAsApp = new(WidgetPlaceKind.SameAsApp);
    public static readonly WidgetPlaceChoice CurrentLocation = new(WidgetPlaceKind.CurrentLocation);
    public static WidgetPlaceChoice Saved(Guid id) => new(WidgetPlaceKind.Saved, id);
}

public static class WidgetPlace
{
    /// Null only when there are no places at all.
    public static Place? Resolve(WidgetPlaceChoice choice, Place? current, IReadOnlyList<Place> saved, Guid? appSelected) =>
        choice.Kind switch
        {
            WidgetPlaceKind.SameAsApp => SameAsApp(current, saved, appSelected),
            WidgetPlaceKind.CurrentLocation => current ?? saved.FirstOrDefault(),
            _ => saved.FirstOrDefault(p => p.Id == choice.Id) ?? SameAsApp(current, saved, appSelected),
        };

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
