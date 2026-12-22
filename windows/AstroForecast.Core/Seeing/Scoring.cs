// windows/AstroForecast.Core/Seeing/Scoring.cs
//
// Purpose:
//   Scores each hour for planets and deep sky from cloud, seeing, transparency, darkness and haze.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Globalization;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.Seeing;

// Port of Seeing/Scoring.swift.

/// <summary>What limited a score.</summary>
public enum FactorKind
{
    /// <summary>Cloud cover.</summary>
    Cloud,
    /// <summary>Unsteady air in general.</summary>
    Seeing,
    /// <summary>A strong jet stream.</summary>
    JetStream,
    /// <summary>Gusty surface wind.</summary>
    Gusts,
    /// <summary>Air cooling fast.</summary>
    Cooling,
    /// <summary>Moist or murky air.</summary>
    Transparency,
    /// <summary>Smoke, dust or haze.</summary>
    Haze,
    /// <summary>The Sun not far enough below the horizon.</summary>
    Twilight,
    /// <summary>Moonlight.</summary>
    Moon,
    /// <summary>A bright sky at the place.</summary>
    LightPollution,
    /// <summary>No hour in the observation windows chosen.</summary>
    NoObservingWindow,
    /// <summary>Nothing.</summary>
    None,
}

/// <summary>
/// Why a score is what it is. <c>Value</c> is the cloud %, jet or gust m/s, AOD (to 0.1), Moon % or Bortle class; 0 for
/// the other kinds.
/// </summary>
/// <param name="Kind">What limited it.</param>
/// <param name="Value">The kind's value (see above); 0 for kinds without one.</param>
public readonly record struct LimitingFactor(FactorKind Kind, double Value = 0)
{
    /// <summary>Cloud capped the score; the total cloud cover, %.</summary>
    /// <param name="percent">The total cloud cover, %.</param>
    /// <returns>The factor.</returns>
    public static LimitingFactor Cloud(int percent) => new(FactorKind.Cloud, percent);
    /// <summary>The jet stream was the largest seeing penalty; its speed, rounded.</summary>
    /// <param name="metersPerSecond">The jet stream's speed, m/s.</param>
    /// <returns>The factor.</returns>
    public static LimitingFactor JetStream(int metersPerSecond) => new(FactorKind.JetStream, metersPerSecond);
    /// <summary>Surface gusts were the largest seeing penalty; the gust speed, rounded.</summary>
    /// <param name="metersPerSecond">The gust speed, m/s.</param>
    /// <returns>The factor.</returns>
    public static LimitingFactor Gusts(int metersPerSecond) => new(FactorKind.Gusts, metersPerSecond);
    /// <summary>Smoke or heavy haze capped the score; the aerosol optical depth, rounded to 0.1.</summary>
    /// <param name="opticalDepth">The aerosol optical depth, to 0.1.</param>
    /// <returns>The factor.</returns>
    public static LimitingFactor Haze(double opticalDepth) => new(FactorKind.Haze, opticalDepth);
    /// <summary>The Moon was up; its illuminated fraction, %.</summary>
    /// <param name="illuminationPercent">The Moon's illuminated fraction, %.</param>
    /// <returns>The factor.</returns>
    public static LimitingFactor Moon(int illuminationPercent) => new(FactorKind.Moon, illuminationPercent);
    /// <summary>The place's sky glow capped the deep-sky score; its Bortle class.</summary>
    /// <param name="bortle">The place's Bortle class.</param>
    /// <returns>The factor.</returns>
    public static LimitingFactor LightPollution(int bortle) => new(FactorKind.LightPollution, bortle);
    /// <summary>Turbulent air (seeing) was the lowest term.</summary>
    public static readonly LimitingFactor Seeing = new(FactorKind.Seeing);
    /// <summary>A fast surface temperature drop was the largest seeing penalty.</summary>
    public static readonly LimitingFactor Cooling = new(FactorKind.Cooling);
    /// <summary>Poor transparency was the lowest term.</summary>
    public static readonly LimitingFactor Transparency = new(FactorKind.Transparency);
    /// <summary>The Sun was too high.</summary>
    public static readonly LimitingFactor Twilight = new(FactorKind.Twilight);
    /// <summary>The user's observation windows hold no run of their chosen consecutive hours.</summary>
    public static readonly LimitingFactor NoObservingWindow = new(FactorKind.NoObservingWindow);
    /// <summary>Nothing limited the score (it is Excellent).</summary>
    public static readonly LimitingFactor None = new(FactorKind.None);

    /// <summary>How bad the value is, for comparing hours of the same kind; 0 for kinds without one.</summary>
    public double Severity => Value;

    /// <summary>The parity exporter's form: "cloud:80", "haze:1.2" (Swift's Double description), "seeing", ….</summary>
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

    /// <summary>A number as Swift's <c>Double.description</c> writes it, e.g. "1.0" or "0.3".</summary>
    /// <param name="value">The number.</param>
    /// <returns>Its text.</returns>
    private static string SwiftDescription(double value)
    {
        var text = value.ToString("R", CultureInfo.InvariantCulture);
        return text.Contains('.') || text.Contains('E') ? text : text + ".0";
    }
}

/// <summary>A rating and what limited it.</summary>
/// <param name="Rating">The rating.</param>
/// <param name="LimitingFactor">What held it down; <c>.none</c> when Excellent.</param>
public readonly record struct Score(Rating Rating, LimitingFactor LimitingFactor);

/// <summary>Choices that change how hours are scored.</summary>
/// Choices that change how hours are scored.
/// <param name="IgnoreMoon">Rate deep-sky darkness by the Sun alone, e.g. for narrowband imaging. Planetary is unaffected.</param>
/// <param name="Bortle">The place's Bortle class, 1 to 9, which caps deep sky (see <see cref="Scoring.LightPollutionCap"/>); null when unknown.</param>
/// <param name="Night">Which hours rate the night: observation windows, twilight and the run length; null is the default.</param>
public sealed record ScoringOptions(bool IgnoreMoon = false, int? Bortle = null, Forecast.NightRatingOptions? Night = null);

/// <summary>Aerosol optical depth (AOD) thresholds for the smoke and haze caps.</summary>
public static class AerosolThresholds
{
    /// <summary>Deep sky is at most Poor from this AOD.</summary>
    public const double DeepSkyPoor = 0.5;
    /// <summary>Deep sky is Bad from this AOD.</summary>
    public const double DeepSkyBad = 1.0;
    /// <summary>Planetary is at most Poor from this AOD: thick smoke dims and reddens planets.</summary>
    public const double PlanetaryPoor = 1.0;

    /// <summary>The AOD rounded to 0.1, as the app shows it; caps, shading and the factor all use it.</summary>
    /// <param name="aod">The aerosol optical depth.</param>
    /// <returns>The AOD rounded to one decimal place.</returns>
    public static double Displayed(double aod) => Math.Round(aod * 10, MidpointRounding.AwayFromZero) / 10;
}

/// <summary>
/// The scoring rules: caps for each condition, and the planetary and deep-sky scores built from them.
/// </summary>
public static class Scoring
{
    /// <summary>
    /// The best rating a cloud cover allows: Bad from 80%, Poor from 50%, Fair from 25%, otherwise uncapped.
    /// </summary>
    /// <param name="totalCloud">Total cloud cover, %.</param>
    /// <returns>The cap.</returns>
    public static Rating CloudCap(double totalCloud) =>
        totalCloud >= 80 ? Rating.Bad : totalCloud >= 50 ? Rating.Poor : totalCloud >= 25 ? Rating.Fair : Rating.Excellent;

    /// <summary>
    /// The best deep-sky rating a sky of this Bortle class allows: Excellent to 3, Good at 4, Fair at 5–6, Poor from 7.
    /// Unknown leaves the score uncapped.
    /// </summary>
    /// <param name="bortle">The Bortle class (1...9), or null when unknown.</param>
    /// <returns>The cap.</returns>
    public static Rating LightPollutionCap(int? bortle) => bortle switch
    {
        null or <= 3 => Rating.Excellent,
        4 => Rating.Good,
        5 or 6 => Rating.Fair,
        _ => Rating.Poor,
    };

    /// <summary>
    /// Compares the displayed (rounded) AOD, see <c>AerosolThresholds.displayed</c>. Deep sky is at most Poor from AOD
    /// 0.5 and Bad from 1.0.
    /// </summary>
    /// <param name="aod">The aerosol optical depth, or null when unknown (uncapped).</param>
    /// <returns>The cap.</returns>
    public static Rating DeepSkyAerosolCap(double? aod)
    {
        if (aod is null) return Rating.Excellent;
        var shown = AerosolThresholds.Displayed(aod.Value);
        return shown >= AerosolThresholds.DeepSkyBad ? Rating.Bad : shown >= AerosolThresholds.DeepSkyPoor ? Rating.Poor : Rating.Excellent;
    }

    /// <summary>
    /// Compares the displayed (rounded) AOD, see <c>AerosolThresholds.displayed</c>. Planetary is at most Poor from AOD
    /// 1.0.
    /// </summary>
    /// <param name="aod">The aerosol optical depth, or null when unknown (uncapped).</param>
    /// <returns>The cap.</returns>
    public static Rating PlanetaryAerosolCap(double? aod) =>
        aod is { } a && AerosolThresholds.Displayed(a) >= AerosolThresholds.PlanetaryPoor ? Rating.Poor : Rating.Excellent;

    /// <summary>
    /// Darkness from the Sun (twilight band) and, unless <c>ignoreMoon</c>, the Moon: a Moon above the horizon costs up
    /// to four steps by illumination.
    /// </summary>
    /// <param name="sunAltitude">The Sun's altitude in degrees.</param>
    /// <param name="moonAltitude">The Moon's altitude in degrees.</param>
    /// <param name="moonIllumination">The Moon's illuminated fraction, 0...1.</param>
    /// <param name="ignoreMoon">True to rate by the Sun alone.</param>
    /// <returns>The darkness rating and its limiting factor (twilight, the Moon, or none).</returns>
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

    /// <summary>
    /// Civil twilight caps planets (Bad at or above −3°, Poor from −6°); thick smoke caps at Poor; seeing is named on a
    /// tie.
    /// </summary>
    /// <param name="cloud">Total cloud cover, %.</param>
    /// <param name="sunAltitude">The Sun's altitude in degrees.</param>
    /// <param name="seeing">The hour's seeing estimate.</param>
    /// <param name="transparency">The hour's transparency; it costs planets one step less than deep sky.</param>
    /// <param name="aerosolOpticalDepth">The AOD, or null when unknown.</param>
    /// <returns>The planetary score: the lowest term and its factor.</returns>
    public static Score Planetary(double cloud, double sunAltitude, SeeingEstimate seeing, Rating transparency,
        double? aerosolOpticalDepth = null) =>
        Lowest(
            (CloudCap(cloud), LimitingFactor.Cloud(Round(cloud))),
            (CivilTwilightCap(sunAltitude), LimitingFactor.Twilight),
            (seeing.Rating, SeeingFactor(seeing)),
            (PlanetaryAerosolCap(aerosolOpticalDepth), HazeOf(aerosolOpticalDepth)),
            (transparency.Shifted(1), LimitingFactor.Transparency));

    /// <summary>
    /// Smoke and haze cap like cloud does; on a tie with haze, cloud is named. The place's Bortle class caps it too,
    /// named after the Moon and twilight.
    /// </summary>
    /// <param name="cloud">Total cloud cover, %.</param>
    /// <param name="transparency">The hour's transparency.</param>
    /// <param name="darkness">
    /// The darkness rating and factor (see <c>darkness(sunAltitude:moonAltitude:moonIllumination:ignoreMoon:)</c>).
    /// </param>
    /// <param name="aerosolOpticalDepth">The AOD, or null when unknown.</param>
    /// <param name="bortle">The place's Bortle class, or null.</param>
    /// <returns>The deep-sky score: the lowest term and its factor.</returns>
    public static Score DeepSky(double cloud, Rating transparency, (Rating Rating, LimitingFactor Factor) darkness,
        double? aerosolOpticalDepth = null, int? bortle = null) =>
        Lowest(
            (CloudCap(cloud), LimitingFactor.Cloud(Round(cloud))),
            (DeepSkyAerosolCap(aerosolOpticalDepth), HazeOf(aerosolOpticalDepth)),
            (darkness.Rating, darkness.Factor),
            (LightPollutionCap(bortle), LimitingFactor.LightPollution(bortle ?? 0)),
            (transparency, LimitingFactor.Transparency));

    /// <summary>
    /// Names the seeing term with the largest penalty. Shear, and seeing with no penalty term (e.g. capped for missing
    /// upper-air data), read as turbulent air.
    /// </summary>
    /// <param name="seeing">The seeing estimate.</param>
    /// <returns>The limiting factor naming the seeing problem.</returns>
    private static LimitingFactor SeeingFactor(SeeingEstimate seeing) => seeing.LargestPenalty switch
    {
        SeeingTerm.JetStream when seeing.JetStreamSpeed is { } jet => LimitingFactor.JetStream(Round(jet)),
        SeeingTerm.Gusts when seeing.WindGusts is { } gusts => LimitingFactor.Gusts(Round(gusts)),
        SeeingTerm.Cooling => LimitingFactor.Cooling,
        _ => LimitingFactor.Seeing,
    };

    /// <summary>The haze factor for an hour's AOD (0 when unknown).</summary>
    /// <param name="aod">The aerosol optical depth, or null when unknown.</param>
    /// <returns>The factor, its AOD rounded as displayed.</returns>
    private static LimitingFactor HazeOf(double? aod) => LimitingFactor.Haze(AerosolThresholds.Displayed(aod ?? 0));

    /// <summary>The planetary twilight cap: Bad from −3°, Poor from −6°, otherwise uncapped.</summary>
    /// <param name="sunAltitude">The Sun's altitude in degrees.</param>
    /// <returns>The cap.</returns>
    private static Rating CivilTwilightCap(double sunAltitude) =>
        sunAltitude >= -3 ? Rating.Bad : sunAltitude >= -6 ? Rating.Poor : Rating.Excellent;

    /// <summary>Listed in tie-break order: the first lowest term wins.</summary>
    /// <param name="terms">The terms in tie-break order (must not be empty).</param>
    /// <returns>The score.</returns>
    private static Score Lowest(params (Rating Rating, LimitingFactor Factor)[] terms)
    {
        var best = terms[0];
        foreach (var term in terms.Skip(1))
            if (term.Rating < best.Rating) best = term;
        return new Score(best.Rating, best.Rating == Rating.Excellent ? LimitingFactor.None : best.Factor);
    }

    /// <summary>Swift's <c>Int(x.rounded())</c>.</summary>
    /// <param name="x">The number.</param>
    /// <returns>It rounded half away from zero.</returns>
    private static int Round(double x) => (int)Math.Round(x, MidpointRounding.AwayFromZero);
}
