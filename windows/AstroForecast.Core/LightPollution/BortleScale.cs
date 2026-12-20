// windows/AstroForecast.Core/LightPollution/BortleScale.cs
//
// Purpose:
//   Converts the World Atlas artificial sky brightness (mcd/m²) to a Bortle class 1 to 9, through the sky's total
//   brightness in magnitudes per square arcsecond. Port of LightPollution/BortleScale.swift.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

namespace AstroForecast.Core.LightPollution;

/// <summary>The brightness-to-Bortle conversion.</summary>
public static class BortleScale
{
    /// <summary>The natural sky background, mcd/m².</summary>
    private const double NaturalBackground = 0.174;
    /// <summary>The luminance of a magnitude-0 source per square arcsecond, cd/m².</summary>
    private const double ZeroMagnitudeLuminance = 1.08e5;
    /// <summary>The darkest sky brightness (SQM, mag/arcsec²) of each class 1 to 8; anything brighter is class 9.</summary>
    private static readonly (double Sqm, int Bortle)[] BandEdges =
        [(21.97, 1), (21.89, 2), (21.69, 3), (20.49, 4), (19.50, 5), (18.94, 6), (18.38, 7), (17.80, 8)];

    /// <summary>The Bortle class for an artificial sky brightness. Negative and NaN values read as no artificial light.</summary>
    /// <param name="value">The artificial brightness, mcd/m².</param>
    /// <returns>The class, 1 (darkest) to 9.</returns>
    public static int BortleClass(double value)
    {
        var artificial = double.IsNaN(value) ? 0 : Math.Max(value, 0);
        var sqm = -2.5 * Math.Log10((artificial + NaturalBackground) / 1000 / ZeroMagnitudeLuminance);
        foreach (var (edge, bortle) in BandEdges) if (sqm >= edge) return bortle;
        return 9;
    }
}
