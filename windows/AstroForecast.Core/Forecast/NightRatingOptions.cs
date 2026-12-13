using System.Text.Json.Serialization;
using NodaTime;

namespace AstroForecast.Core.Forecast;

// Port of Forecast/NightRatingOptions.swift.

/// A span of the night the user can observe in, in whole local hours of the place. 19 to 24 covers the hours starting
/// 19:00 to 23:00; an end at or before the start runs past midnight (22 to 2 covers 22:00 to 01:00), and an end equal
/// to the start covers the whole day.
public readonly record struct ObservationWindow
{
    [JsonConstructor]
    public ObservationWindow(int startHour, int endHour)
    {
        StartHour = Math.Clamp(startHour, 0, 23);
        EndHour = Math.Clamp(endHour, 1, 24);
    }

    /// The hour the window opens, 0–23.
    public int StartHour { get; }
    /// The hour it closes, 1–24 (24 is midnight).
    public int EndHour { get; }

    /// How many hours the window covers, 1–24.
    [JsonIgnore]
    public int Length => Wrapped(EndHour - StartHour) is var length && length == 0 ? 24 : length;

    /// Whether the hour starting at `hour` (0–23) lies in the window.
    public bool Contains(int hour) => Wrapped(hour - StartHour) < Length;

    private static int Wrapped(int hours) => ((hours % 24) + 24) % 24;
}

/// How the user observes, which decides the hours a night's scores are taken from.
public sealed record NightRatingOptions
{
    public const int MaximumWindows = 2;
    public const int MinimumConsecutiveHours = 1;
    public const int MaximumConsecutiveHours = 8;
    /// Deep sky is in twilight while the Sun is at or above this altitude (astronomical twilight).
    public const double DeepSkyTwilightAltitude = -18;
    /// Planets are in twilight while the Sun is at or above this altitude (civil twilight).
    public const double PlanetaryTwilightAltitude = -6;

    private readonly IReadOnlyList<ObservationWindow> _windows = [];
    private readonly int _consecutiveHours = 1;

    /// The spans of the night to rate, at most `MaximumWindows`; empty rates the whole night.
    public IReadOnlyList<ObservationWindow> Windows
    {
        get => _windows;
        init => _windows = (value ?? []).Take(MaximumWindows).ToList();
    }

    /// Leave twilight hours out of the scores: the user observes only in full dark.
    public bool IgnoreTwilight { get; init; }

    /// The run of hours a night is scored by. 1 scores by the best window (`BestWindow.Find`); more scores by the
    /// best average over that many consecutive rated hours, and a window without such a run has no score.
    public int ConsecutiveHours
    {
        get => _consecutiveHours;
        init => _consecutiveHours = Math.Clamp(value, MinimumConsecutiveHours, MaximumConsecutiveHours);
    }

    public bool Equals(NightRatingOptions? other) =>
        other is not null && Windows.SequenceEqual(other.Windows) && IgnoreTwilight == other.IgnoreTwilight
        && ConsecutiveHours == other.ConsecutiveHours;

    public override int GetHashCode() => HashCode.Combine(Windows.Count, IgnoreTwilight, ConsecutiveHours);

    /// Whether the hour starting at `time` lies in one of the windows (always, with none).
    public bool IsInWindows(double time, DateTimeZone zone)
    {
        if (Windows.Count == 0) return true;
        var hour = HourOf(time, zone);
        return Windows.Any(w => w.Contains(hour));
    }

    /// `items` split by window, in window order and keeping their own order; with no windows, all of them as one.
    /// An item in two overlapping windows is in both.
    public IReadOnlyList<IReadOnlyList<T>> HoursByWindow<T>(IReadOnlyList<T> items, Func<T, double> time, DateTimeZone zone)
    {
        if (Windows.Count == 0) return [items];
        var hours = items.Select(i => HourOf(time(i), zone)).ToList();
        return Windows.Select(w => (IReadOnlyList<T>)items.Where((_, i) => w.Contains(hours[i])).ToList()).ToList();
    }

    private static int HourOf(double time, DateTimeZone zone) =>
        Instant.FromUnixTimeTicks((long)Math.Round(time * NodaConstants.TicksPerSecond)).InZone(zone).Hour;
}
