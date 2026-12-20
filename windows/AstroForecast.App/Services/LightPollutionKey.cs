// windows/AstroForecast.App/Services/LightPollutionKey.cs
//
// Purpose:
//   The lightpollutionmap.info API key compiled into this build (see AstroForecast.App.csproj), or null when the
//   build has none.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Reflection;

namespace AstroForecast.App.Services;

/// <summary>The API key this build carries.</summary>
internal static class LightPollutionKey
{
    /// <summary>The key, or null when the build was made without one (automatic Bortle lookups are then skipped).</summary>
    public static string? Value { get; } = typeof(LightPollutionKey).Assembly
        .GetCustomAttributes<AssemblyMetadataAttribute>()
        .FirstOrDefault(a => a.Key == "LightPollutionApiKey")?.Value;
}
