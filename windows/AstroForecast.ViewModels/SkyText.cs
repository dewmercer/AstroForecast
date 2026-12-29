// windows/AstroForecast.ViewModels/SkyText.cs
//
// Purpose:
//   The "What's up" lines (eclipses, planets, meteor showers and deep-sky objects) and the night as
//   shareable text.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Sky;
using NodaTime;

namespace AstroForecast.ViewModels;

// Port of the Apple app's SkyText.swift.

/// <summary>What a "What's up" line is about, which picks its icon.</summary>
public enum SkyLineKind
{
    /// <summary>A lunar eclipse.</summary>
    Eclipse,
    /// <summary>A planet.</summary>
    Planet,
    /// <summary>A meteor shower.</summary>
    Shower,
    /// <summary>A deep-sky object.</summary>
    DeepSky,
    /// <summary>Nothing is up.</summary>
    Nothing,
}

/// <summary>A line of the "What's up" section.</summary>
/// <param name="Kind">What the line is about.</param>
/// <param name="Text">The line's text.</param>
public sealed record SkyLine(SkyLineKind Kind, string Text);

/// <summary>The lines of a night's "What's up" section.</summary>
/// <param name="text">The text lookup.</param>
/// <param name="formats">The number and time formatters.</param>
public sealed class SkyText(Text text, Formats formats)
{
    /// <summary>
    /// An eclipse first, then the planets in the order they are highest (or a line saying none is up), then showers.
    /// </summary>
    /// <param name="sky">The night's sky.</param>
    /// <param name="evening">The night's evening date.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <returns>The lines, in display order.</returns>
    public IReadOnlyList<SkyLine> Lines(SkyTonight sky, LocalDate evening, DateTimeZone zone)
    {
        var lines = new List<SkyLine>();
        if (sky.LunarEclipse is { } eclipse) lines.Add(new(SkyLineKind.Eclipse, Eclipse(eclipse, zone)));
        if (sky.Planets.Count == 0) lines.Add(new(SkyLineKind.Nothing, text["No planets well up in the dark hours"]));
        lines.AddRange(sky.Planets.Select(p => new SkyLine(SkyLineKind.Planet, Planet(p, zone))));
        lines.AddRange(sky.Showers.Select(s => new SkyLine(SkyLineKind.Shower, Shower(s, evening))));
        lines.AddRange(sky.DeepSky.Select(d => new SkyLine(SkyLineKind.DeepSky, DeepSky(d, zone))));
        return lines;
    }

    /// <summary>"M31 · galaxy · highest 80° at 19:40"</summary>
    /// <param name="visible">The object's visibility.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <returns>The line.</returns>
    public string DeepSky(DeepSkyVisibility visible, DateTimeZone zone) =>
        text.T("%@ · %@ · highest %@ at %@", visible.Object.Id, text[Name(visible.Object.Type)],
            formats.Degrees(visible.HighestAltitude), formats.Time(visible.HighestAt, zone));

    /// <summary>The kind's name, in lower case.</summary>
    /// <param name="type">The kind of object.</param>
    /// <returns>The catalog key.</returns>
    public static string Name(DeepSkyType type) => type switch
    {
        DeepSkyType.Galaxy => "galaxy",
        DeepSkyType.GlobularCluster => "globular cluster",
        DeepSkyType.OpenCluster => "open cluster",
        DeepSkyType.Nebula => "nebula",
        DeepSkyType.PlanetaryNebula => "planetary nebula",
        _ => "supernova remnant",
    };

    /// <summary>"Jupiter · up 21:10–06:20 · highest 52° at 04:40"</summary>
    /// <param name="planet">The planet's visibility.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <returns>The line.</returns>
    public string Planet(PlanetVisibility planet, DateTimeZone zone) =>
        text.T("%@ · up %@ · highest %@ at %@", text[Name(planet.Planet)], formats.Range(planet.Visible, zone),
            formats.Degrees(planet.HighestAltitude), formats.Time(planet.HighestAt, zone));

    /// <summary>"Geminids · peak Mon 14 Dec · up to 150 an hour", or "peak tonight" on the night of the peak.</summary>
    /// <param name="active">The active shower.</param>
    /// <param name="evening">The night's evening date.</param>
    /// <returns>The line.</returns>
    public string Shower(ActiveShower active, LocalDate evening) => active.Peak == evening
        ? text.T("%@ · peak tonight · up to %lld an hour", text[Name(active.Shower)], active.Shower.ZenithalHourlyRate())
        : text.T("%@ · peak %@ · up to %lld an hour", text[Name(active.Shower)], formats.Day(active.Peak),
            active.Shower.ZenithalHourlyRate());

    /// <summary>
    /// "Total lunar eclipse · 17:27–20:56 · totality 18:31–19:53", or "Partial lunar eclipse · 17:27–20:56".
    /// </summary>
    /// <param name="eclipse">The eclipse.</param>
    /// <param name="zone">The zone times are shown in.</param>
    /// <returns>The line.</returns>
    public string Eclipse(LunarEclipse eclipse, DateTimeZone zone) => eclipse.Totality is { } totality
        ? text.T("Total lunar eclipse · %@ · totality %@", formats.Range(eclipse.PartialPhase, zone), formats.Range(totality, zone))
        : text.T("Partial lunar eclipse · %@", formats.Range(eclipse.PartialPhase, zone));

    /// <summary>The planet's name as a catalog key, as the Apple app's.</summary>
    /// <param name="planet">The planet.</param>
    /// <returns>The catalog key (the planet's English name).</returns>
    public static string Name(Planet planet) => planet.ToString();

    /// <summary>The shower's name as a catalog key.</summary>
    /// <param name="shower">The shower.</param>
    /// <returns>The catalog key.</returns>
    public static string Name(MeteorShower shower) => shower switch
    {
        MeteorShower.EtaAquariids => "Eta Aquariids",
        MeteorShower.SouthernDeltaAquariids => "Southern Delta Aquariids",
        _ => shower.ToString(),
    };
}

/// <summary>
/// The night as text, as the Apple app shares it: "Tonight · Thu 10 Dec · London", a line per score (rating with best
/// window, or the reason), then "Astro Forecast · Weather data by Open-Meteo.com".
/// </summary>
public static class ForecastShareText
{
    /// <summary>The shared text for a night.</summary>
    /// <param name="night">The night.</param>
    /// <param name="isTonight">Whether it is tonight.</param>
    /// <param name="placeName">The place's name.</param>
    /// <param name="p">The presenter that words the scores.</param>
    /// <returns>The lines, joined by newlines.</returns>
    public static string Text(Core.Forecast.NightForecast night, bool isTonight, string placeName, NightPresenter p)
    {
        var lines = new List<string> { p.Formats.NightTitle(night.Window, isTonight, p.Now) + " · " + placeName };
        if (night.Hours.Count == 0)
        {
            lines.Add(p.Text["No dark hours left to forecast"]);
        }
        else
        {
            foreach (var kind in new[] { NightScoreKind.Planetary, NightScoreKind.DeepSky })
            {
                var line = p.Line(night, kind);
                lines.Add(p.Text.T("%@: %@", line.Name, line.RatingLabel) + " · " + (line.BestWindow ?? line.Reason));
            }
        }
        lines.Add("Astro Forecast · " + p.Text["Weather data by Open-Meteo.com"]);
        return string.Join("\n", lines);
    }
}
