using System.Globalization;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.Seeing;

// Port of Seeing/Scoring.swift.

public enum FactorKind { Cloud, Seeing, JetStream, Gusts, Cooling, Transparency, Haze, Twilight, Moon, LightPollution, NoObservingWindow, None }

/// Why a score is what it is. `Value` is the cloud %, jet or gust m/s, AOD (to 0.1), Moon % or Bortle class; 0 for the other kinds.
public readonly record struct LimitingFactor(FactorKind Kind, double Value = 0)
{
    public static LimitingFactor Cloud(int percent) => new(FactorKind.Cloud, percent);
    public static LimitingFactor JetStream(int metersPerSecond) => new(FactorKind.JetStream, metersPerSecond);
    /// Surface gusts were the largest seeing penalty; the gust speed, rounded.
    public static LimitingFactor Gusts(int metersPerSecond) => new(FactorKind.Gusts, metersPerSecond);
    /// Smoke or heavy haze capped the score; the aerosol optical depth, rounded to 0.1.
    public static LimitingFactor Haze(double opticalDepth) => new(FactorKind.Haze, opticalDepth);
    public static LimitingFactor Moon(int illuminationPercent) => new(FactorKind.Moon, illuminationPercent);
    /// The place's sky glow capped the deep-sky score; its Bortle class.
    public static LimitingFactor LightPollution(int bortle) => new(FactorKind.LightPollution, bortle);
    public static readonly LimitingFactor Seeing = new(FactorKind.Seeing);
    /// A fast surface temperature drop was the largest seeing penalty.
    public static readonly LimitingFactor Cooling = new(FactorKind.Cooling);
    public static readonly LimitingFactor Transparency = new(FactorKind.Transparency);
    public static readonly LimitingFactor Twilight = new(FactorKind.Twilight);
    /// The user's observation windows hold no run of their chosen consecutive hours.
    public static readonly LimitingFactor NoObservingWindow = new(FactorKind.NoObservingWindow);
    public static readonly LimitingFactor None = new(FactorKind.None);

    /// How bad the value is, for comparing hours of the same kind; 0 for kinds without one.
    public double Severity => Value;

    /// The parity exporter's form: "cloud:80", "haze:1.2" (Swift's Double description), "seeing", ….
    public string ParityString => Kind switch
    {
        FactorKind.Cloud => $"cloud:{(int)Value}",
        FactorKind.JetStream => $"jetStream:{(int)Value}",
        FactorKind.Gusts => $"gusts:{(int)Value}",
        FactorKind.Moon => $"moon:{(int)Value}",
        FactorKind.LightPollution => $"lightPollution:{(int)Value}",
        FactorKind.Haze => "haze:" + SwiftDescription(Value),
        _ => char.ToLowerInvariant(Kind.ToString()[0]) + Kind.ToString()[1..],
    };

    private static string SwiftDescription(double value)
    {
        var text = value.ToString("R", CultureInfo.InvariantCulture);
        return text.Contains('.') || text.Contains('E') ? text : text + ".0";
    }
}

public readonly record struct Score(Rating Rating, LimitingFactor LimitingFactor);

/// Choices that change how hours are scored.
/// <param name="IgnoreMoon">Rate deep-sky darkness by the Sun alone, e.g. for narrowband imaging. Planetary is unaffected.</param>
/// <param name="Bortle">The place's Bortle class, which caps deep sky (see <see cref="Scoring.LightPollutionCap"/>); null when unknown.</param>
/// <param name="Night">Which hours rate the night: observation windows, twilight and the run length; null is the default.</param>
public sealed record ScoringOptions(bool IgnoreMoon = false, int? Bortle = null, Forecast.NightRatingOptions? Night = null);

/// Aerosol optical depth (AOD) thresholds for the smoke and haze caps.
public static class AerosolThresholds
{
    /// Deep sky is at most Poor from this AOD.
    public const double DeepSkyPoor = 0.5;
    /// Deep sky is Bad from this AOD.
    public const double DeepSkyBad = 1.0;
    /// Planetary is at most Poor from this AOD: thick smoke dims and reddens planets.
    public const double PlanetaryPoor = 1.0;

    /// The AOD rounded to 0.1, as the app shows it; caps, shading and the factor all use it.
    public static double Displayed(double aod) => Math.Round(aod * 10, MidpointRounding.AwayFromZero) / 10;
}

public static class Scoring
{
    public static Rating CloudCap(double totalCloud) =>
        totalCloud >= 80 ? Rating.Bad : totalCloud >= 50 ? Rating.Poor : totalCloud >= 25 ? Rating.Fair : Rating.Excellent;

    /// The best deep-sky rating a sky of this Bortle class allows: Excellent to 3, Good at 4, Fair at 5–6, Poor from 7.
    /// Unknown leaves the score uncapped.
    public static Rating LightPollutionCap(int? bortle) => bortle switch
    {
        null or <= 3 => Rating.Excellent,
        4 => Rating.Good,
        5 or 6 => Rating.Fair,
        _ => Rating.Poor,
    };

    public static Rating DeepSkyAerosolCap(double? aod)
    {
        if (aod is null) return Rating.Excellent;
        var shown = AerosolThresholds.Displayed(aod.Value);
        return shown >= AerosolThresholds.DeepSkyBad ? Rating.Bad : shown >= AerosolThresholds.DeepSkyPoor ? Rating.Poor : Rating.Excellent;
    }

    public static Rating PlanetaryAerosolCap(double? aod) =>
        aod is { } a && AerosolThresholds.Displayed(a) >= AerosolThresholds.PlanetaryPoor ? Rating.Poor : Rating.Excellent;

    /// Darkness from the Sun (twilight band) and, unless `ignoreMoon`, the Moon: a Moon above the horizon costs up to
    /// four steps by illumination.
    public static (Rating Rating, LimitingFactor Factor) Darkness(double sunAltitude, double moonAltitude,
        double moonIllumination, bool ignoreMoon = false)
    {
        var sun = sunAltitude >= -6 ? Rating.Bad
            : sunAltitude >= -12 ? Rating.Poor
            : sunAltitude >= -18 ? Rating.Fair
            : Rating.Excellent;
        if (!ignoreMoon && moonAltitude > 0)
        {
            var penalty = (int)Math.Round(moonIllumination * 4, MidpointRounding.AwayFromZero);
            var rating = sun.Shifted(-penalty);
            if (rating < sun)
                return (rating, LimitingFactor.Moon((int)Math.Round(moonIllumination * 100, MidpointRounding.AwayFromZero)));
        }
        return (sun, sun < Rating.Excellent ? LimitingFactor.Twilight : LimitingFactor.None);
    }

    /// Civil twilight caps planets (Bad at or above −3°, Poor from −6°); thick smoke caps at Poor; seeing is named on a tie.
    public static Score Planetary(double cloud, double sunAltitude, SeeingEstimate seeing, Rating transparency,
        double? aerosolOpticalDepth = null) =>
        Lowest(
            (CloudCap(cloud), LimitingFactor.Cloud(Round(cloud))),
            (CivilTwilightCap(sunAltitude), LimitingFactor.Twilight),
            (seeing.Rating, SeeingFactor(seeing)),
            (PlanetaryAerosolCap(aerosolOpticalDepth), HazeOf(aerosolOpticalDepth)),
            (transparency.Shifted(1), LimitingFactor.Transparency));

    /// Smoke and haze cap like cloud does; on a tie with haze, cloud is named. The place's Bortle class caps it too,
    /// named after the Moon and twilight.
    public static Score DeepSky(double cloud, Rating transparency, (Rating Rating, LimitingFactor Factor) darkness,
        double? aerosolOpticalDepth = null, int? bortle = null) =>
        Lowest(
            (CloudCap(cloud), LimitingFactor.Cloud(Round(cloud))),
            (DeepSkyAerosolCap(aerosolOpticalDepth), HazeOf(aerosolOpticalDepth)),
            (darkness.Rating, darkness.Factor),
            (LightPollutionCap(bortle), LimitingFactor.LightPollution(bortle ?? 0)),
            (transparency, LimitingFactor.Transparency));

    private static LimitingFactor SeeingFactor(SeeingEstimate seeing) => seeing.LargestPenalty switch
    {
        SeeingTerm.JetStream when seeing.JetStreamSpeed is { } jet => LimitingFactor.JetStream(Round(jet)),
        SeeingTerm.Gusts when seeing.WindGusts is { } gusts => LimitingFactor.Gusts(Round(gusts)),
        SeeingTerm.Cooling => LimitingFactor.Cooling,
        _ => LimitingFactor.Seeing,
    };

    private static LimitingFactor HazeOf(double? aod) => LimitingFactor.Haze(AerosolThresholds.Displayed(aod ?? 0));

    private static Rating CivilTwilightCap(double sunAltitude) =>
        sunAltitude >= -3 ? Rating.Bad : sunAltitude >= -6 ? Rating.Poor : Rating.Excellent;

    /// Listed in tie-break order: the first lowest term wins.
    private static Score Lowest(params (Rating Rating, LimitingFactor Factor)[] terms)
    {
        var best = terms[0];
        foreach (var term in terms.Skip(1))
            if (term.Rating < best.Rating) best = term;
        return new Score(best.Rating, best.Rating == Rating.Excellent ? LimitingFactor.None : best.Factor);
    }

    /// Swift's `Int(x.rounded())`.
    private static int Round(double x) => (int)Math.Round(x, MidpointRounding.AwayFromZero);
}
