// windows/AstroForecast.Core/Forecast/ForecastModels.cs
//
// Purpose:
//   The forecast's result types: scored hours, night scores, best windows, nights and tonight's summary.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.Core.Seeing;

namespace AstroForecast.Core.Forecast;

// Ports of Forecast/{ForecastModels,BestWindow,TonightSummary}.swift.

/// <summary>One dark hour, scored: its weather, seeing, transparency, Sun and Moon, and both scores.</summary>
/// <param name="Time">The start of the hour.</param>
/// <param name="Weather">The hour's forecast weather.</param>
/// <param name="Seeing">The hour's seeing estimate.</param>
/// <param name="Transparency">The hour's transparency.</param>
/// <param name="DewRisk">Whether dew is likely on optics (<c>DewModel</c>).</param>
/// <param name="SunAltitude">The Sun's altitude at the middle of the hour, degrees.</param>
/// <param name="MoonAltitude">The Moon's altitude at the middle of the hour, degrees.</param>
/// <param name="MoonIllumination">The Moon's illuminated fraction, 0...1.</param>
/// <param name="Planetary">The planetary score.</param>
/// <param name="DeepSky">The deep-sky score.</param>
/// <param name="AerosolOpticalDepth">
/// Aerosol optical depth (smoke, dust, haze) from CAMS, or null when unavailable.
/// </param>
public sealed record HourForecast(
    double Time,
    WeatherHour Weather,
    SeeingEstimate Seeing,
    Rating Transparency,
    bool DewRisk,
    double SunAltitude,
    double MoonAltitude,
    double MoonIllumination,
    Score Planetary,
    Score DeepSky,
    /// Aerosol optical depth (smoke, dust, haze) from CAMS, or null when unavailable.
    double? AerosolOpticalDepth = null);

/// <summary>
/// How much to trust a forecast: normal, or low (the models disagree, or the data is far out or incomplete).
/// </summary>
public enum Confidence
{
    /// <summary>The usual trust.</summary>
    Normal,
    /// <summary>The models disagree, or the data is far out or incomplete.</summary>
    Low,
}

/// <summary>One of a night's two scores: its rating, the window it comes from, and what limited it.</summary>
/// <param name="Rating">The night's rating.</param>
/// <param name="Window">The hours the rating comes from; null when the night has no score.</param>
/// <param name="LimitingFactor">What held the night down.</param>
public readonly record struct NightScore(Rating Rating, Interval? Window, LimitingFactor LimitingFactor);

/// <summary>One night's forecast: its dark window, scored hours, both night scores, confidence and the Moon.</summary>
/// <param name="Window">The night's noon-to-noon window and its dark hours.</param>
/// <param name="Hours">The dark hours that have weather data.</param>
/// <param name="Planetary">The night's planetary score.</param>
/// <param name="DeepSky">The night's deep-sky score.</param>
/// <param name="Confidence">Confidence in the cloud forecast.</param>
/// <param name="SeeingConfidence">Confidence in the seeing (low without upper-air data).</param>
/// <param name="MoonIlluminationAtMidnight">The Moon's illuminated fraction at local midnight, 0...1.</param>
/// <param name="Moon">Moon rises and sets across the whole noon-to-noon window.</param>
/// <param name="CloudSpread">
/// The global models' mean cloud spread over the dark hours, in percentage points (<c>ModelSpread</c>); null when
/// unknown.
/// </param>
public sealed record NightForecast(
    NightWindow Window,
    /// The dark hours that have weather data.
    IReadOnlyList<HourForecast> Hours,
    NightScore Planetary,
    NightScore DeepSky,
    Confidence Confidence,
    Confidence SeeingConfidence,
    double MoonIlluminationAtMidnight,
    /// Moon rises and sets across the whole noon-to-noon window.
    MoonNight Moon,
    /// The global models' mean cloud spread over the dark hours, in points (`ModelSpread`); null when unknown.
    double? CloudSpread = null)
{
    /// <summary>Nights are identified by when their window starts.</summary>
    public double Id => Window.Start;

    /// <summary>The models disagree enough on cloud that the night is low confidence.</summary>
    public bool ModelsDisagree => (CloudSpread ?? 0) >= OpenMeteo.ModelSpread.Disagreement;

    /// <inheritdoc/>
    public bool Equals(NightForecast? other) =>
        other is not null && Window.Equals(other.Window) && Hours.SequenceEqual(other.Hours)
        && Planetary == other.Planetary && DeepSky == other.DeepSky && Confidence == other.Confidence
        && SeeingConfidence == other.SeeingConfidence && MoonIlluminationAtMidnight == other.MoonIlluminationAtMidnight
        && Moon.Equals(other.Moon) && CloudSpread == other.CloudSpread;

    /// <inheritdoc/>
    public override int GetHashCode() => HashCode.Combine(Window, Hours.Count, Planetary, DeepSky);

    /// <summary>
    /// The selected night if it is listed and has dark hours, else tonight, or the first night with dark hours when
    /// tonight has none. Null when no night has dark hours.
    /// </summary>
    /// <param name="selected">The selected night's id (its window start), or null.</param>
    /// <param name="nights">The nights, earliest first.</param>
    /// <returns>The night to show, or null.</returns>
    public static NightForecast? DefaultNight(double? selected, IReadOnlyList<NightForecast> nights)
    {
        var selectable = nights.Where(n => n.Hours.Count > 0).ToList();
        return selectable.FirstOrDefault(n => n.Id == selected) ?? selectable.FirstOrDefault();
    }
}

/// <summary>Window-finding over a chronological series of hourly ratings.</summary>
public static class BestWindow
{
    /// <summary>One hour in seconds: hours this far apart are consecutive.</summary>
    private const double Hour = 3600;

    /// <summary>
    /// The best contiguous run of hours: the highest rating reached by a run of at least two hours, taking the longest
    /// such run (earliest on a tie). With no 2-hour run, the best single hour. Runs are only considered down to one
    /// step below the best single hour. Input must be in chronological order.
    /// </summary>
    /// <param name="hours">Each hour's start and rating, earliest first.</param>
    /// <returns>The window's rating and span, or null when <c>hours</c> is empty.</returns>
    public static (Rating Rating, Interval Interval)? Find(IReadOnlyList<(double Time, Rating Rating)> hours)
    {
        if (hours.Count == 0) return null;
        var peak = hours[0];
        foreach (var h in hours.Skip(1))
            if (h.Rating > peak.Rating) peak = h;
        var floor = peak.Rating.Shifted(-1);
        for (var threshold = Rating.Excellent; threshold >= floor; threshold--)
        {
            (int Start, int Count)? best = null;
            foreach (var run in Runs(hours, threshold))
                if (run.Count >= 2 && run.Count > (best?.Count ?? 0)) best = run;
            if (best is { } b) return (threshold, new Interval(hours[b.Start].Time, hours[b.Start + b.Count - 1].Time + Hour));
        }
        return (peak.Rating, new Interval(peak.Time, peak.Time + Hour));
    }

    /// <summary>
    /// The run of exactly <c>length</c> consecutive hours with the highest mean rating (the earliest on a tie), rated
    /// by that mean rounded half up. Hours must be one hour apart to be consecutive. Null when no run is that long.
    /// </summary>
    /// <param name="hours">The hours and their ratings, in time order.</param>
    /// <param name="length">How many consecutive hours.</param>
    /// <returns>The run's mean rating and its span, or null when no run is that long.</returns>
    public static (Rating Rating, Interval Interval)? BestAverage(IReadOnlyList<(double Time, Rating Rating)> hours, int length)
    {
        if (length < 1) return null;
        (int Total, int Start)? best = null;
        var runStart = 0;
        for (var index = 0; index < hours.Count; index++)
        {
            if (index > 0 && hours[index].Time - hours[index - 1].Time != Hour) runStart = index;
            var start = index - length + 1;
            if (start < runStart) continue;
            var total = 0;
            for (var i = start; i <= index; i++) total += (int)hours[i].Rating;
            if (total > (best?.Total ?? int.MinValue)) best = (total, start);
        }
        if (best is not { } b) return null;
        return (RatingMath.Clamping((double)b.Total / length),
            new Interval(hours[b.Start].Time, hours[b.Start + length - 1].Time + Hour));
    }

    /// <summary>The runs of consecutive hours rated at least <c>threshold</c>.</summary>
    /// <param name="hours">The hours and their ratings, in time order.</param>
    /// <param name="threshold">The lowest rating counted.</param>
    /// <returns>Each run's first index and length.</returns>
    private static List<(int Start, int Count)> Runs(IReadOnlyList<(double Time, Rating Rating)> hours, Rating threshold)
    {
        var result = new List<(int, int)>();
        int? start = null;
        for (var index = 0; index < hours.Count; index++)
        {
            var qualifies = hours[index].Rating >= threshold;
            var continues = index > 0 && hours[index].Time - hours[index - 1].Time == Hour;
            if (qualifies)
            {
                if (start is null || !continues)
                {
                    if (start is { } s) result.Add((s, index - s));
                    start = index;
                }
            }
            else if (start is { } s)
            {
                result.Add((s, index - s));
                start = null;
            }
        }
        if (start is { } last) result.Add((last, hours.Count - last));
        return result;
    }
}

/// <summary>What a glance surface shows: tonight's night, the two after it, and how fresh the data is.</summary>
/// <param name="PlaceId">The place's id.</param>
/// <param name="PlaceName">The place's name.</param>
/// <param name="TimeZone">The place's time zone.</param>
/// <param name="Night">Tonight (or the first night with dark hours).</param>
/// <param name="LaterNights">Every night after <c>night</c>, so <c>advanced()</c> can still show two.</param>
/// <param name="FetchedAt">When the forecast was fetched.</param>
/// <param name="IsStale">True when a fetch failed and the data is older than <c>staleAfter</c>.</param>
public sealed record TonightSummary(
    Guid PlaceId,
    string PlaceName,
    NodaTime.DateTimeZone TimeZone,
    NightForecast Night,
    /// Every night after `Night`, so `Advanced` can still show two.
    IReadOnlyList<NightForecast> LaterNights,
    double FetchedAt,
    bool IsStale)
{
    /// <summary>Cached data older than this, after a failed fetch, counts as stale.</summary>
    public const double StaleAfter = 6 * 3600;

    /// <summary>The (at most two) nights after <c>Night</c>.</summary>
    public IReadOnlyList<NightForecast> NextNights => LaterNights.Take(2).ToList();

    /// <summary>
    /// Picks tonight with the app's rule (<c>NightForecast.DefaultNight</c>); null when no night has dark hours.
    /// </summary>
    /// <param name="place">The place.</param>
    /// <param name="nights">The nights, earliest first.</param>
    /// <param name="fetchedAt">When the forecast was fetched.</param>
    /// <param name="fetchFailed">Whether the latest fetch failed (the forecast turns stale 6 hours after it was fetched).</param>
    /// <param name="now">The current time.</param>
    /// <returns>Tonight's summary, or null when no night has dark hours.</returns>
    public static TonightSummary? Make(Place place, IReadOnlyList<NightForecast> nights, double fetchedAt, bool fetchFailed, double now)
    {
        if (NightForecast.DefaultNight(null, nights) is not { } night) return null;
        var following = nights.SkipWhile(n => n.Id != night.Id).Skip(1).ToList();
        return new TonightSummary(place.Id, place.Name, night.Window.TimeZone, night, following, fetchedAt,
            fetchFailed && now - fetchedAt > StaleAfter);
    }

    /// <summary>
    /// Once this night is over: the next night with dark hours becomes tonight, keeping fetch time and freshness.
    /// </summary>
    /// <returns>The next night's summary, or null.</returns>
    public TonightSummary? Advanced()
    {
        if (LaterNights.FirstOrDefault(n => n.Hours.Count > 0) is not { } next) return null;
        return this with { Night = next, LaterNights = LaterNights.SkipWhile(n => n.Id != next.Id).Skip(1).ToList() };
    }

    /// <summary>The same summary, shown as stale.</summary>
    /// <returns>A copy with <c>isStale</c> set.</returns>
    public TonightSummary MarkedStale() => this with { IsStale = true };

    /// <inheritdoc/>
    public bool Equals(TonightSummary? other) =>
        other is not null && PlaceId == other.PlaceId && PlaceName == other.PlaceName && TimeZone.Id == other.TimeZone.Id
        && Night.Equals(other.Night) && LaterNights.SequenceEqual(other.LaterNights) && FetchedAt == other.FetchedAt
        && IsStale == other.IsStale;

    /// <inheritdoc/>
    public override int GetHashCode() => HashCode.Combine(PlaceId, Night, FetchedAt, IsStale);
}
