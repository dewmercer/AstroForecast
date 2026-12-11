using AstroForecast.Core.Sky;
using NodaTime;

namespace AstroForecast.ViewModels;

// Port of the Apple app's SkyText.swift.

public enum SkyLineKind { Eclipse, Planet, Shower, DeepSky, Nothing }

/// A line of the "What's up" section.
public sealed record SkyLine(SkyLineKind Kind, string Text);

public sealed class SkyText(Text text, Formats formats)
{
    /// An eclipse first, then the planets in the order they are highest (or a line saying none is up), then showers.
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

    /// "M31 · galaxy · highest 80° at 19:40"
    public string DeepSky(DeepSkyVisibility visible, DateTimeZone zone) =>
        text.T("%@ · %@ · highest %@ at %@", visible.Object.Id, text[Name(visible.Object.Type)],
            formats.Degrees(visible.HighestAltitude), formats.Time(visible.HighestAt, zone));

    public static string Name(DeepSkyType type) => type switch
    {
        DeepSkyType.Galaxy => "galaxy",
        DeepSkyType.GlobularCluster => "globular cluster",
        DeepSkyType.OpenCluster => "open cluster",
        DeepSkyType.Nebula => "nebula",
        DeepSkyType.PlanetaryNebula => "planetary nebula",
        _ => "supernova remnant",
    };

    /// "Jupiter · up 21:10–06:20 · highest 52° at 04:40"
    public string Planet(PlanetVisibility planet, DateTimeZone zone) =>
        text.T("%@ · up %@ · highest %@ at %@", text[Name(planet.Planet)], formats.Range(planet.Visible, zone),
            formats.Degrees(planet.HighestAltitude), formats.Time(planet.HighestAt, zone));

    /// "Geminids · peak Mon 14 Dec · up to 150 an hour", or "peak tonight" on the night of the peak.
    public string Shower(ActiveShower active, LocalDate evening) => active.Peak == evening
        ? text.T("%@ · peak tonight · up to %lld an hour", text[Name(active.Shower)], active.Shower.ZenithalHourlyRate())
        : text.T("%@ · peak %@ · up to %lld an hour", text[Name(active.Shower)], formats.Day(active.Peak),
            active.Shower.ZenithalHourlyRate());

    /// "Total lunar eclipse · 17:27–20:56 · totality 18:31–19:53", or "Partial lunar eclipse · 17:27–20:56".
    public string Eclipse(LunarEclipse eclipse, DateTimeZone zone) => eclipse.Totality is { } totality
        ? text.T("Total lunar eclipse · %@ · totality %@", formats.Range(eclipse.PartialPhase, zone), formats.Range(totality, zone))
        : text.T("Partial lunar eclipse · %@", formats.Range(eclipse.PartialPhase, zone));

    /// The catalog keys, as the Apple app's.
    public static string Name(Planet planet) => planet.ToString();

    public static string Name(MeteorShower shower) => shower switch
    {
        MeteorShower.EtaAquariids => "Eta Aquariids",
        MeteorShower.SouthernDeltaAquariids => "Southern Delta Aquariids",
        _ => shower.ToString(),
    };
}

/// The night as text, as the Apple app shares it: "Tonight · Thu 10 Dec · London", a line per score (rating with
/// best window, or the reason), then "Astro Forecast · Weather data by Open-Meteo.com".
public static class ForecastShareText
{
    public static string Text(Core.Forecast.NightForecast night, bool isTonight, string placeName, NightPresenter p)
    {
        var lines = new List<string> { p.Formats.NightTitle(night.Window, isTonight) + " · " + placeName };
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
