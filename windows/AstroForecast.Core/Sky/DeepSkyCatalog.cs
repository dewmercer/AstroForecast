// windows/AstroForecast.Core/Sky/DeepSkyCatalog.cs
//
// Purpose:
//   The deep-sky catalogue and which of its objects are well placed on a night.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Astronomy;

namespace AstroForecast.Core.Sky;

// Port of Sky/DeepSkyCatalog.swift (generated from it: keep the two lists the same).

/// <summary>The kinds of deep-sky object in the catalogue.</summary>
public enum DeepSkyType
{
    /// <summary>A galaxy.</summary>
    Galaxy,
    /// <summary>A globular star cluster.</summary>
    GlobularCluster,
    /// <summary>An open star cluster.</summary>
    OpenCluster,
    /// <summary>A diffuse nebula.</summary>
    Nebula,
    /// <summary>A planetary nebula.</summary>
    PlanetaryNebula,
    /// <summary>A supernova remnant.</summary>
    SupernovaRemnant,
}

/// <summary>
/// A deep-sky object at its J2000 position (precession since 2000 doesn't matter for "is it well up tonight").
/// </summary>
/// <param name="Id">The catalogue designation, e.g. "M31".</param>
/// <param name="Type">What kind of object it is.</param>
/// <param name="Position">Its J2000 right ascension and declination.</param>
/// <param name="Magnitude">Visual magnitude: lower is brighter.</param>
public sealed record DeepSkyObject(string Id, DeepSkyType Type, Equatorial Position, double Magnitude)
{
    /// <summary>Creates an object from catalogue notation.</summary>
    /// <param name="id">The designation, e.g. "M31".</param>
    /// <param name="type">The kind of object.</param>
    /// <param name="raHours">Right ascension, hours.</param>
    /// <param name="raMinutes">Right ascension, minutes.</param>
    /// <param name="decDegrees">Declination, whole degrees (negative in the south).</param>
    /// <param name="decArcminutes">Declination, arcminutes (negative when the degrees are zero in the south).</param>
    /// <param name="magnitude">Visual magnitude.</param>
    public DeepSkyObject(string id, DeepSkyType type, double raHours, double raMinutes, double decDegrees, double decArcminutes,
        double magnitude)
        : this(id, type, new Equatorial((raHours + raMinutes / 60) * 15,
            decDegrees < 0 || (decDegrees == 0 && decArcminutes < 0)
                ? decDegrees - Math.Abs(decArcminutes) / 60 : decDegrees + decArcminutes / 60), magnitude) { }
}

/// <summary>A curated set of the brighter Messier objects.</summary>
public static class DeepSkyCatalog
{
    /// <summary>The catalogue, in Messier order.</summary>
    public static readonly IReadOnlyList<DeepSkyObject> Objects =
    [
        new("M1", DeepSkyType.SupernovaRemnant, 5, 34.5, 22, 1, 8.4),
        new("M2", DeepSkyType.GlobularCluster, 21, 33.5, -0, -49, 6.5),
        new("M3", DeepSkyType.GlobularCluster, 13, 42.2, 28, 23, 6.2),
        new("M4", DeepSkyType.GlobularCluster, 16, 23.6, -26, 32, 5.6),
        new("M5", DeepSkyType.GlobularCluster, 15, 18.6, 2, 5, 5.6),
        new("M6", DeepSkyType.OpenCluster, 17, 40.3, -32, 15, 4.2),
        new("M7", DeepSkyType.OpenCluster, 17, 53.9, -34, 48, 3.3),
        new("M8", DeepSkyType.Nebula, 18, 3.6, -24, 23, 6.0),
        new("M10", DeepSkyType.GlobularCluster, 16, 57.1, -4, 6, 6.6),
        new("M11", DeepSkyType.OpenCluster, 18, 51.1, -6, 16, 5.8),
        new("M12", DeepSkyType.GlobularCluster, 16, 47.2, -1, 57, 6.7),
        new("M13", DeepSkyType.GlobularCluster, 16, 41.7, 36, 28, 5.8),
        new("M15", DeepSkyType.GlobularCluster, 21, 30.0, 12, 10, 6.2),
        new("M16", DeepSkyType.Nebula, 18, 18.8, -13, 47, 6.0),
        new("M17", DeepSkyType.Nebula, 18, 20.8, -16, 11, 6.0),
        new("M20", DeepSkyType.Nebula, 18, 2.6, -23, 2, 6.3),
        new("M22", DeepSkyType.GlobularCluster, 18, 36.4, -23, 54, 5.1),
        new("M27", DeepSkyType.PlanetaryNebula, 19, 59.6, 22, 43, 7.5),
        new("M31", DeepSkyType.Galaxy, 0, 42.7, 41, 16, 3.4),
        new("M33", DeepSkyType.Galaxy, 1, 33.9, 30, 39, 5.7),
        new("M35", DeepSkyType.OpenCluster, 6, 8.9, 24, 20, 5.1),
        new("M36", DeepSkyType.OpenCluster, 5, 36.1, 34, 8, 6.0),
        new("M37", DeepSkyType.OpenCluster, 5, 52.4, 32, 33, 5.6),
        new("M38", DeepSkyType.OpenCluster, 5, 28.7, 35, 50, 6.4),
        new("M39", DeepSkyType.OpenCluster, 21, 32.2, 48, 26, 4.6),
        new("M41", DeepSkyType.OpenCluster, 6, 46.0, -20, 44, 4.5),
        new("M42", DeepSkyType.Nebula, 5, 35.4, -5, 27, 4.0),
        new("M44", DeepSkyType.OpenCluster, 8, 40.1, 19, 59, 3.7),
        new("M45", DeepSkyType.OpenCluster, 3, 47.0, 24, 7, 1.6),
        new("M46", DeepSkyType.OpenCluster, 7, 41.8, -14, 49, 6.1),
        new("M47", DeepSkyType.OpenCluster, 7, 36.6, -14, 30, 4.4),
        new("M48", DeepSkyType.OpenCluster, 8, 13.8, -5, 48, 5.5),
        new("M50", DeepSkyType.OpenCluster, 7, 3.2, -8, 20, 5.9),
        new("M51", DeepSkyType.Galaxy, 13, 29.9, 47, 12, 8.4),
        new("M52", DeepSkyType.OpenCluster, 23, 24.2, 61, 35, 7.3),
        new("M55", DeepSkyType.GlobularCluster, 19, 40.0, -30, 58, 6.3),
        new("M57", DeepSkyType.PlanetaryNebula, 18, 53.6, 33, 2, 8.8),
        new("M63", DeepSkyType.Galaxy, 13, 15.8, 42, 2, 8.6),
        new("M64", DeepSkyType.Galaxy, 12, 56.7, 21, 41, 8.5),
        new("M67", DeepSkyType.OpenCluster, 8, 51.4, 11, 49, 6.1),
        new("M81", DeepSkyType.Galaxy, 9, 55.6, 69, 4, 6.9),
        new("M82", DeepSkyType.Galaxy, 9, 55.8, 69, 41, 8.4),
        new("M83", DeepSkyType.Galaxy, 13, 37.0, -29, 52, 7.6),
        new("M87", DeepSkyType.Galaxy, 12, 30.8, 12, 23, 8.6),
        new("M92", DeepSkyType.GlobularCluster, 17, 17.1, 43, 8, 6.4),
        new("M94", DeepSkyType.Galaxy, 12, 50.9, 41, 7, 8.2),
        new("M97", DeepSkyType.PlanetaryNebula, 11, 14.8, 55, 1, 9.9),
        new("M101", DeepSkyType.Galaxy, 14, 3.2, 54, 21, 7.9),
        new("M104", DeepSkyType.Galaxy, 12, 40.0, -11, 37, 8.0),
        new("M106", DeepSkyType.Galaxy, 12, 19.0, 47, 18, 8.4),
    ];
}
