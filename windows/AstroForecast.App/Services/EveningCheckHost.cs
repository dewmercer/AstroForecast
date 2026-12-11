using AstroForecast.Core.OpenMeteo;
using AstroForecast.ViewModels;

namespace AstroForecast.App.Services;

/// `AstroForecast.exe --evening-check`, run by the scheduled task: no window; checks tonight, shows the notification
/// if the rule says so, and exits.
internal static class EveningCheckHost
{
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
