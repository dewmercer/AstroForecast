// windows/AstroForecast.Core/Sky/MeteorShowers.cs
//
// Purpose:
//   The annual meteor showers and which are active on a night.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using NodaTime;

namespace AstroForecast.Core.Sky;

// Port of Sky/MeteorShowers.swift.

/// <summary>
/// The major annual meteor showers (International Meteor Organization calendar). Dates move by a day or so from year to
/// year; the table's are typical.
/// </summary>
public enum MeteorShower
{
    /// <summary>The showers, in calendar order of their peaks.</summary>
    Quadrantids, Lyrids, EtaAquariids, SouthernDeltaAquariids, Perseids, Draconids, Orionids, Leonids, Geminids, Ursids,
}

/// <summary>A shower active on a night, with the date of its peak.</summary>
/// <param name="Shower">The shower.</param>
/// <param name="Peak">The peak's year, month and day.</param>
public sealed record ActiveShower(MeteorShower Shower, LocalDate Peak);

/// <summary>Looks up the showers active on a night.</summary>
public static class MeteorShowers
{
    /// <summary>(month, day) of the first and last active days and of the peak.</summary>
    /// <param name="Start">The first active day.</param>
    /// <param name="Peak">The peak day.</param>
    /// <param name="End">The last active day.</param>
    private readonly record struct Activity((int Month, int Day) Start, (int Month, int Day) Peak, (int Month, int Day) End);

    /// <summary>The shower's activity dates.</summary>
    /// <param name="shower">The shower.</param>
    /// <returns>The first, peak and last days of activity.</returns>
    private static Activity ActivityOf(MeteorShower shower) => shower switch
    {
        MeteorShower.Quadrantids => new((12, 28), (1, 3), (1, 12)),
        MeteorShower.Lyrids => new((4, 14), (4, 22), (4, 30)),
        MeteorShower.EtaAquariids => new((4, 19), (5, 6), (5, 28)),
        MeteorShower.SouthernDeltaAquariids => new((7, 12), (7, 30), (8, 23)),
        MeteorShower.Perseids => new((7, 17), (8, 12), (8, 24)),
        MeteorShower.Draconids => new((10, 6), (10, 8), (10, 10)),
        MeteorShower.Orionids => new((10, 2), (10, 21), (11, 7)),
        MeteorShower.Leonids => new((11, 6), (11, 17), (11, 30)),
        MeteorShower.Geminids => new((12, 4), (12, 14), (12, 20)),
        _ => new((12, 17), (12, 22), (12, 26)),
    };

    /// <summary>Meteors an hour at the peak under a perfect sky with the radiant overhead.</summary>
    /// <param name="shower">The shower.</param>
    /// <returns>The typical peak rate, meteors per hour.</returns>
    public static int ZenithalHourlyRate(this MeteorShower shower) => shower switch
    {
        MeteorShower.Quadrantids => 110,
        MeteorShower.Lyrids => 18,
        MeteorShower.EtaAquariids => 50,
        MeteorShower.SouthernDeltaAquariids => 25,
        MeteorShower.Perseids => 100,
        MeteorShower.Draconids => 10,
        MeteorShower.Orionids => 20,
        MeteorShower.Leonids => 15,
        MeteorShower.Geminids => 150,
        _ => 10,
    };

    /// <summary>The radiant's declination in degrees, at the peak.</summary>
    /// <param name="shower">The shower.</param>
    /// <returns>The radiant's declination, degrees.</returns>
    public static double RadiantDeclination(this MeteorShower shower) => shower switch
    {
        MeteorShower.Quadrantids => 49,
        MeteorShower.Lyrids => 33,
        MeteorShower.EtaAquariids => -1,
        MeteorShower.SouthernDeltaAquariids => -16,
        MeteorShower.Perseids => 58,
        MeteorShower.Draconids => 54,
        MeteorShower.Orionids => 16,
        MeteorShower.Leonids => 21,
        MeteorShower.Geminids => 32,
        _ => 75,
    };

    /// <summary>
    /// The showers active on the night that starts on <c>evening</c>, with the date of each one's peak.
    /// </summary>
    /// <param name="evening">The night's evening date.</param>
    /// <returns>The active showers, or none when the date is incomplete.</returns>
    public static IReadOnlyList<ActiveShower> Active(LocalDate evening)
    {
        var today = evening.Month * 100 + evening.Day;
        var active = new List<ActiveShower>();
        foreach (var shower in Enum.GetValues<MeteorShower>())
        {
            var (start, peak, end) = ActivityOf(shower);
            int first = start.Month * 100 + start.Day, last = end.Month * 100 + end.Day;
            var wraps = first > last;
            if (wraps ? !(today >= first || today <= last) : !(today >= first && today <= last)) continue;
            var peakValue = peak.Month * 100 + peak.Day;
            var peakYear = wraps && peakValue < first && today >= first ? evening.Year + 1 : evening.Year;
            active.Add(new ActiveShower(shower, new LocalDate(peakYear, peak.Month, peak.Day)));
        }
        return active;
    }
}
