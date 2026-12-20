// windows/AstroForecast.App/App.xaml.cs
//
// Purpose:
//   The WinUI application: the data folder, launch, the main window and notification clicks.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.App.Services;
using AstroForecast.Core.LightPollution;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.ViewModels;
using Microsoft.UI.Xaml;

namespace AstroForecast.App;

/// <summary>The WinUI application: opens the main window.</summary>
public partial class App : Application
{
    /// <summary>The main window, once launched.</summary>
    private MainWindow? _window;

    /// <summary>Loads App.xaml's resources.</summary>
    public App() => InitializeComponent();

    /// <summary>
    /// Everything lives in %LOCALAPPDATA%\AstroForecast: places.json, settings.json, observing-log.json and the
    /// forecast cache.
    /// </summary>
    public static string DataDirectory =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AstroForecast");

    /// <inheritdoc/>
    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        var store = new AppStore(DataDirectory);
        var client = new OpenMeteoClient(new HttpClientFetcher(), new ForecastCache(Path.Combine(DataDirectory, "Cache")));
        IStrings strings = new ResourceStrings(Program.Language);
        var nights = new NightsViewModel(client, store, strings) { PrefetchesOtherPlaces = true };
        var places = new PlacesViewModel(store, new WindowsLocationService(), strings);
        var settings = new SettingsViewModel(store, strings);
        var alert = new AlertSettingsViewModel(store, new ScheduledTaskService(), strings);
        var log = new LogViewModel(new LogStore(DataDirectory), strings, () => store.Settings);
        var lightPollution = new LightPollutionClient(LightPollutionKey.Value, new HttpClientFetcher());
        var autoBortle = new AutoBortle(store, lightPollution.BortleAsync);
        _window = new MainWindow(nights, places, settings, alert, () => new AddPlaceViewModel(client, strings, null, store), store, strings, log, autoBortle);

        // Notification clicks in this process (Program registered for them), and second launches redirected here
        // (a click, or the Start menu while open): each brings the window forward, a click also opens its night.
        var window = _window;
        Notifications.OnInvoked(link => window.DispatcherQueue.TryEnqueue(() => window.OpenLink(link)));
        Microsoft.Windows.AppLifecycle.AppInstance.GetCurrent().Activated += (_, e) =>
            window.DispatcherQueue.TryEnqueue(() => window.OpenLink(Notifications.Link(e)));

        _window.Activate();
        _window.OpenLink(Notifications.Link(Microsoft.Windows.AppLifecycle.AppInstance.GetCurrent().GetActivatedEventArgs()));
        // Re-create the task so it points at this copy of the app (it may have moved), or remove a stale one.
        alert.Sync();  // in the background
    }
}
