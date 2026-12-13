using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.Core.Seeing;
using NodaTime;
using Interval = AstroForecast.Core.Models.Interval;

namespace AstroForecast.Core.Forecast;

/// Port of Forecast/ForecastBuilder.swift: scores each dark hour and each night.
public static class ForecastBuilder
{
    public static IReadOnlyList<NightForecast> Build(ForecastBundle bundle, Coordinate coordinate, double now,
        int nightCount = 7, ScoringOptions? options = null)
    {
        options ??= new ScoringOptions();
        var weatherByTime = new Dictionary<double, WeatherHour>();
        foreach (var hour in bundle.Weather.Hours) weatherByTime.TryAdd(hour.Time, hour);
        var cutoff = now - 3600;
        var windows = UpcomingNights(now, nightCount, bundle.Weather.TimeZone, coordinate);
        return windows.Select((window, index) =>
        {
            var hours = new List<HourForecast>();
            foreach (var time in window.DarkHours)
            {
                if (time < cutoff || !weatherByTime.TryGetValue(time, out var weather)) continue;
                hours.Add(HourOf(weather, weatherByTime.GetValueOrDefault(time - 3600),
                    bundle.Aerosol.TryGetValue(time, out var aod) ? aod : null, coordinate, options));
            }
            var spreads = hours.Where(h => bundle.Spread.ContainsKey(h.Time)).Select(h => bundle.Spread[h.Time]).ToList();
            return NightOf(window, hours, index, coordinate, spreads.Count == 0 ? null : spreads.Average(),
                options.Night ?? new NightRatingOptions());
        }).ToList();
    }

    /// `count` nights starting with the one still to come or in progress. The block containing `now` is skipped once it
    /// is past its midnight with no dark hour left (the midnight check keeps a night without dark hours in the afternoon).
    private static IReadOnlyList<NightWindow> UpcomingNights(double now, int count, DateTimeZone timeZone, Coordinate coordinate)
    {
        var windows = NightCalendar.Nights(now, count + 1, timeZone, coordinate);
        if (windows.Count == 0) return windows;
        var first = windows[0];
        var midnight = first.Start + (first.End - first.Start) / 2;
        var isOver = now >= midnight && !first.DarkHours.Any(t => t >= now);
        return windows.Skip(isOver ? 1 : 0).Take(count).ToList();
    }

    private static HourForecast HourOf(WeatherHour weather, WeatherHour? previous, double? aerosol, Coordinate coordinate,
        ScoringOptions options)
    {
        var time = weather.Time;
        var seeing = SeeingModel.Estimate(weather, previous);
        var transparency = TransparencyModel.Rating(weather, aerosol);
        var sun = Solar.Altitude(time, coordinate);
        var moon = Lunar.Altitude(time, coordinate);
        var illumination = Lunar.Illumination(time);
        var darkness = Scoring.Darkness(sun, moon, illumination, options.IgnoreMoon);
        return new HourForecast(time, weather, seeing, transparency, DewModel.IsRisk(weather), sun, moon, illumination,
            Scoring.Planetary(weather.CloudCover, sun, seeing, transparency, aerosol),
            Scoring.DeepSky(weather.CloudCover, transparency, darkness, aerosol, options.Bortle),
            aerosol);
    }

    private static NightForecast NightOf(NightWindow window, IReadOnlyList<HourForecast> hours, int index, Coordinate coordinate,
        double? cloudSpread, NightRatingOptions rating)
    {
        // Later nights are less certain; so is any night the global models disagree on.
        var disagree = (cloudSpread ?? 0) >= ModelSpread.Disagreement;
        var deepSky = window.Darkness == Darkness.None
            ? new NightScore(Rating.Bad, null, LimitingFactor.Twilight)
            : NightScoreOf(hours, h => h.DeepSky, rating, NightRatingOptions.DeepSkyTwilightAltitude, window.TimeZone);
        var planetary = NightScoreOf(hours, h => h.Planetary, rating, NightRatingOptions.PlanetaryTwilightAltitude, window.TimeZone);
        return new NightForecast(window, hours, planetary, deepSky,
            index < 3 && !disagree ? Confidence.Normal : Confidence.Low,
            index < 2 && !disagree ? Confidence.Normal : Confidence.Low,
            Lunar.Illumination(window.Start + 12 * 3600),
            Lunar.RiseAndSet(new Interval(window.Start, window.End), coordinate),
            cloudSpread);
    }

    /// The night's score from the hours `options` rate, taking each observation window on its own (the whole night with
    /// none) and keeping the best: the highest rating, then the longer best window, then the earlier. Twilight is left
    /// out when ignored (the Sun at or above `twilightAltitude`). With one consecutive hour a window's score is its best
    /// window (`BestWindow.Find`); with more, its best average over that many consecutive hours (`BestWindow.BestAverage`),
    /// so a shorter window has none. With no score in any window the night is Bad, limited by twilight when a window had
    /// one before twilight was left out, else by having no observing window.
    public static NightScore NightScoreOf(IReadOnlyList<HourForecast> hours, Func<HourForecast, Score> score,
        NightRatingOptions? options = null, double twilightAltitude = NightRatingOptions.DeepSkyTwilightAltitude,
        DateTimeZone? zone = null)
    {
        if (hours.Count == 0) return new NightScore(Rating.Bad, null, LimitingFactor.None);
        options ??= new NightRatingOptions();
        (Rating Rating, Interval Interval)? Best(IReadOnlyList<HourForecast> rated)
        {
            var series = rated.Select(h => (h.Time, score(h).Rating)).ToList();
            return options.ConsecutiveHours <= 1 ? BestWindow.Find(series) : BestWindow.BestAverage(series, options.ConsecutiveHours);
        }
        var windows = options.HoursByWindow(hours, h => h.Time, zone ?? DateTimeZone.Utc);
        var candidates = windows
            .Select(w => options.IgnoreTwilight ? w.Where(h => h.SunAltitude < twilightAltitude).ToList() : w)
            .Select(Best).OfType<(Rating Rating, Interval Interval)>().ToList();
        if (candidates.Count == 0)
        {
            var factor = options.IgnoreTwilight && windows.Any(w => Best(w) is not null)
                ? LimitingFactor.Twilight : LimitingFactor.NoObservingWindow;
            return new NightScore(Rating.Bad, null, factor);
        }
        var best = candidates[0];
        foreach (var next in candidates.Skip(1))
        {
            if (next.Rating != best.Rating) { if (next.Rating > best.Rating) best = next; continue; }
            if (next.Interval.Duration != best.Interval.Duration) { if (next.Interval.Duration > best.Interval.Duration) best = next; continue; }
            if (next.Interval.Start < best.Interval.Start) best = next;
        }
        var factors = hours.Where(h => h.Time >= best.Interval.Start && h.Time < best.Interval.End)
            .Select(h => score(h).LimitingFactor);
        return new NightScore(best.Rating, best.Interval, MostFrequent(factors));
    }

    /// The most frequent kind of factor, with its most severe value among those hours; ties go to the kind seen first.
    private static LimitingFactor MostFrequent(IEnumerable<LimitingFactor> factors)
    {
        var counts = new List<(LimitingFactor Factor, int Count)>();
        foreach (var factor in factors)
        {
            var i = counts.FindIndex(entry => entry.Factor.Kind == factor.Kind);
            if (i < 0)
            {
                counts.Add((factor, 1));
                continue;
            }
            var entry = counts[i];
            counts[i] = (factor.Severity > entry.Factor.Severity ? factor : entry.Factor, entry.Count + 1);
        }
        (LimitingFactor Factor, int Count)? best = null;
        foreach (var entry in counts)
            if (entry.Count > (best?.Count ?? 0)) best = entry;
        return best?.Factor ?? LimitingFactor.None;
    }
}
