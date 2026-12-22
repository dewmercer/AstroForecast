// windows/AstroForecast.Core/Forecast/NightRatingOptions.cs
//
// Purpose:
//   How nights are rated: observation windows, ignoring twilight and the run of consecutive hours.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Text.Json.Serialization;
using NodaTime;

namespace AstroForecast.Core.Forecast;

// Port of Forecast/NightRatingOptions.swift.

/// <summary>
/// A span of the night the user can observe in, in whole local hours of the place. 19 to 24 covers the hours starting
/// 19:00 to 23:00; an end at or before the start runs past midnight (22 to 2 covers 22:00 to 01:00), and an end equal
/// to the start covers the whole day.
/// </summary>
public readonly record struct ObservationWindow
{
    /// <summary>Creates a window, clamping the hours into range.</summary>
    /// <param name="startHour">The opening hour, clamped to 0–23.</param>
    /// <param name="endHour">The closing hour, clamped to 1–24.</param>
    [JsonConstructor]
    public ObservationWindow(int startHour, int endHour)
    {
        StartHour = Math.Clamp(startHour, 0, 23);
        EndHour = Math.Clamp(endHour, 1, 24);
    }

    /// <summary>The hour the window opens, 0–23.</summary>
    public int StartHour { get; }
    /// <summary>The hour it closes, 1–24 (24 is midnight).</summary>
    public int EndHour { get; }

    /// <summary>How many hours the window covers, 1–24.</summary>
    [JsonIgnore]
    public int Length => Wrapped(EndHour - StartHour) is var length && length == 0 ? 24 : length;

    /// <summary>Whether the hour starting at <c>hour</c> (0–23) lies in the window.</summary>
    /// <param name="hour">The hour, 0–23.</param>
    /// <returns>True when it is in the window.</returns>
    public bool Contains(int hour) => Wrapped(hour - StartHour) < Length;

    /// <summary>Wraps an hour count into 0–23.</summary>
    /// <param name="hours">Any number of hours.</param>
    /// <returns>The count modulo 24, never negative.</returns>
    private static int Wrapped(int hours) => ((hours % 24) + 24) % 24;
}

/// <summary>How the user observes, which decides the hours a night's scores are taken from.</summary>
public sealed record NightRatingOptions
{
    /// <summary>The most observation windows the user can set.</summary>
    public const int MaximumWindows = 2;
    /// <summary>The fewest consecutive hours a night's score can be rated over.</summary>
    public const int MinimumConsecutiveHours = 1;
    /// <summary>The most consecutive hours a night's score can be rated over.</summary>
    public const int MaximumConsecutiveHours = 8;
    /// <summary>Deep sky is in twilight while the Sun is at or above this altitude, in degrees (astronomical twilight).</summary>
    public const double DeepSkyTwilightAltitude = -18;
    /// <summary>Planets are in twilight while the Sun is at or above this altitude, in degrees (civil twilight).</summary>
    public const double PlanetaryTwilightAltitude = -6;

    /// <summary>The spans of the night to rate, at most <c>maximumWindows</c>; empty rates the whole night.</summary>
    private readonly IReadOnlyList<ObservationWindow> _windows = [];
    /// <summary>
    /// The run of hours a night is scored by. 1 scores by the best window (<c>BestWindow.find</c>); more scores by the
    /// best average over that many consecutive rated hours, and a night without such a run has no score.
    /// </summary>
    private readonly int _consecutiveHours = 1;

    /// <summary>The spans of the night to rate, at most <c>MaximumWindows</c>; empty rates the whole night.</summary>
    public IReadOnlyList<ObservationWindow> Windows
    {
        get => _windows;
        init => _windows = (value ?? []).Take(MaximumWindows).ToList();
    }

    /// <summary>Leave twilight hours out of the scores: the user observes only in full dark.</summary>
    public bool IgnoreTwilight { get; init; }

    /// <summary>
    /// The run of hours a night is scored by. 1 scores by the best window (<c>BestWindow.Find</c>); more scores by the
    /// best average over that many consecutive rated hours, and a window without such a run has no score.
    /// </summary>
    public int ConsecutiveHours
    {
        get => _consecutiveHours;
        init => _consecutiveHours = Math.Clamp(value, MinimumConsecutiveHours, MaximumConsecutiveHours);
    }

    /// <inheritdoc/>
    public bool Equals(NightRatingOptions? other) =>
        other is not null && Windows.SequenceEqual(other.Windows) && IgnoreTwilight == other.IgnoreTwilight
        && ConsecutiveHours == other.ConsecutiveHours;

    /// <inheritdoc/>
    public override int GetHashCode() => HashCode.Combine(Windows.Count, IgnoreTwilight, ConsecutiveHours);

    /// <summary>Whether the hour starting at <c>time</c> lies in one of the windows (always, with none).</summary>
    /// <param name="time">The hour's start.</param>
    /// <param name="zone">The place's time zone, which the windows' hours are read in.</param>
    /// <returns>True when the hour is in a window or there are none.</returns>
    public bool IsInWindows(double time, DateTimeZone zone)
    {
        if (Windows.Count == 0) return true;
        var hour = HourOf(time, zone);
        return Windows.Any(w => w.Contains(hour));
    }

    /// <summary>
    /// <c>items</c> split by window, in window order and keeping their own order; with no windows, all of them as one.
    /// An item in two overlapping windows is in both.
    /// </summary>
    /// <param name="items">The items (hours), in order.</param>
    /// <param name="time">Reads an item's hour start.</param>
    /// <param name="zone">The place's time zone, which the windows' hours are read in.</param>
    /// <returns>One list per window, or a single list of everything with no windows.</returns>
    public IReadOnlyList<IReadOnlyList<T>> HoursByWindow<T>(IReadOnlyList<T> items, Func<T, double> time, DateTimeZone zone)
    {
        if (Windows.Count == 0) return [items];
        var hours = items.Select(i => HourOf(time(i), zone)).ToList();
        return Windows.Select(w => (IReadOnlyList<T>)items.Where((_, i) => w.Contains(hours[i])).ToList()).ToList();
    }

    /// <summary>The local hour of day a time falls in.</summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <param name="zone">The time zone.</param>
    /// <returns>The hour, 0–23.</returns>
    private static int HourOf(double time, DateTimeZone zone) =>
        Instant.FromUnixTimeTicks((long)Math.Round(time * NodaConstants.TicksPerSecond)).InZone(zone).Hour;
}
