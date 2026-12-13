// windows/AstroForecast.App/Services/EveningCheckHost.cs
//
// Purpose:
//   Runs the evening alert check headless for the scheduled task, then exits.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.OpenMeteo;
using AstroForecast.ViewModels;

namespace AstroForecast.App.Services;

/// <summary>
/// <c>AstroForecast.exe --evening-check</c>, run by the scheduled task: no window; checks tonight, shows the
/// notification if the rule says so, and exits.
/// </summary>
internal static class EveningCheckHost
{
    /// <summary>Runs the check, waiting at most 2 minutes.</summary>
    /// <returns>0 when it ran, 1 when it failed (the next evening tries again).</returns>
    public static int Run()
    {
        try
        {
            Notifications.Register();
            var store = new AppStore(App.DataDirectory);
            var client = new OpenMeteoClient(new HttpClientFetcher(), new ForecastCache(Path.Combine(App.DataDirectory, "Cache")));
            var check = new EveningCheck(client, store, new ResourceStrings(Program.Language));
            using var timeout = new CancellationTokenSource(TimeSpan.FromMinutes(2));
            Task.Run(() => check.RunAsync(alert =>
            {
                Notifications.Show(alert);
                return Task.CompletedTask;
            }, timeout.Token)).GetAwaiter().GetResult();
            return 0;
        }
        catch (Exception)
        {
            return 1;  // The next evening tries again.
        }
    }
}
