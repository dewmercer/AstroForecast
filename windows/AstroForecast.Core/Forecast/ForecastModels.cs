using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.Core.Seeing;

namespace AstroForecast.Core.Forecast;

// Ports of Forecast/{ForecastModels,BestWindow,TonightSummary}.swift.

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

public enum Confidence { Normal, Low }

public readonly record struct NightScore(Rating Rating, Interval? Window, LimitingFactor LimitingFactor);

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
    public double Id => Window.Start;

    /// The models disagree enough on cloud that the night is low confidence.
    public bool ModelsDisagree => (CloudSpread ?? 0) >= OpenMeteo.ModelSpread.Disagreement;

    public bool Equals(NightForecast? other) =>
        other is not null && Window.Equals(other.Window) && Hours.SequenceEqual(other.Hours)
        && Planetary == other.Planetary && DeepSky == other.DeepSky && Confidence == other.Confidence
        && SeeingConfidence == other.SeeingConfidence && MoonIlluminationAtMidnight == other.MoonIlluminationAtMidnight
        && Moon.Equals(other.Moon) && CloudSpread == other.CloudSpread;

    public override int GetHashCode() => HashCode.Combine(Window, Hours.Count, Planetary, DeepSky);

    /// The selected night if it is listed and has dark hours, else tonight, or the first night with dark hours when
    /// tonight has none. Null when no night has dark hours.
    public static NightForecast? DefaultNight(double? selected, IReadOnlyList<NightForecast> nights)
    {
        var selectable = nights.Where(n => n.Hours.Count > 0).ToList();
        return selectable.FirstOrDefault(n => n.Id == selected) ?? selectable.FirstOrDefault();
    }
}

public static class BestWindow
{
    private const double Hour = 3600;

    /// The best contiguous run of hours: the highest rating reached by a run of at least two hours, taking the longest
    /// such run (earliest on a tie). With no 2-hour run, the best single hour. Runs are only considered down to one
    /// step below the best single hour. Input must be in chronological order.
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

    /// The run of exactly `length` consecutive hours with the highest mean rating (the earliest on a tie), rated by that
    /// mean rounded half up. Hours must be one hour apart to be consecutive. Null when no run is that long.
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

/// What a glance surface shows: tonight's night, the two after it, and how fresh the data is.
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
    /// Cached data older than this, after a failed fetch, counts as stale.
    public const double StaleAfter = 6 * 3600;

    /// The (at most two) nights after `Night`.
    public IReadOnlyList<NightForecast> NextNights => LaterNights.Take(2).ToList();

    /// Picks tonight with the app's rule (`NightForecast.DefaultNight`); null when no night has dark hours.
    public static TonightSummary? Make(Place place, IReadOnlyList<NightForecast> nights, double fetchedAt, bool fetchFailed, double now)
    {
        if (NightForecast.DefaultNight(null, nights) is not { } night) return null;
        var following = nights.SkipWhile(n => n.Id != night.Id).Skip(1).ToList();
        return new TonightSummary(place.Id, place.Name, night.Window.TimeZone, night, following, fetchedAt,
            fetchFailed && now - fetchedAt > StaleAfter);
    }

    /// Once this night is over: the next night with dark hours becomes tonight, keeping fetch time and freshness.
    public TonightSummary? Advanced()
    {
        if (LaterNights.FirstOrDefault(n => n.Hours.Count > 0) is not { } next) return null;
        return this with { Night = next, LaterNights = LaterNights.SkipWhile(n => n.Id != next.Id).Skip(1).ToList() };
    }

    /// The same summary, shown as stale.
    public TonightSummary MarkedStale() => this with { IsStale = true };

    public bool Equals(TonightSummary? other) =>
        other is not null && PlaceId == other.PlaceId && PlaceName == other.PlaceName && TimeZone.Id == other.TimeZone.Id
        && Night.Equals(other.Night) && LaterNights.SequenceEqual(other.LaterNights) && FetchedAt == other.FetchedAt
        && IsStale == other.IsStale;

    public override int GetHashCode() => HashCode.Combine(PlaceId, Night, FetchedAt, IsStale);
}
