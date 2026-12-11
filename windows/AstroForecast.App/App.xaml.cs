using AstroForecast.App.Services;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.ViewModels;
using Microsoft.UI.Xaml;

namespace AstroForecast.App;

public partial class App : Application
{
    private MainWindow? _window;

    public App() => InitializeComponent();

    /// Everything lives in %LOCALAPPDATA%\AstroForecast: places.json, settings.json and the forecast cache.
    public static string DataDirectory =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AstroForecast");

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        var store = new AppStore(DataDirectory);
        var client = new OpenMeteoClient(new HttpClientFetcher(), new ForecastCache(Path.Combine(DataDirectory, "Cache")));
        IStrings strings = new ResourceStrings();
        var nights = new NightsViewModel(client, store, strings);
        var places = new PlacesViewModel(store, new WindowsLocationService(), strings);
        var settings = new SettingsViewModel(store, strings);
        _window = new MainWindow(nights, places, settings, () => new AddPlaceViewModel(client, strings, null, store), store, strings);
        _window.Activate();
    }
}
