using AstroForecast.ViewModels;
using Microsoft.Windows.AppLifecycle;
using Microsoft.Windows.AppNotifications;
using Microsoft.Windows.AppNotifications.Builder;

namespace AstroForecast.App.Services;

/// Windows App SDK app notifications. The app is unpackaged, so every process registers at startup; a click carries
/// the night link (`NightLink`) back as the "night" argument.
internal static class Notifications
{
    private const string NightArgument = "night";
    private static bool _registered;

    public static void Register()
    {
        if (_registered) return;
        try
        {
            AppNotificationManager.Default.Register();
            _registered = true;
        }
        catch (Exception)
        {
            // Notifications unavailable (e.g. blocked by policy): the app works without them.
        }
    }

    public static void Show(EveningAlert alert)
    {
        var notification = new AppNotificationBuilder()
            .AddArgument(NightArgument, alert.Argument)
            .AddText(alert.Title)
            .AddText(alert.Body)
            .BuildNotification();
        AppNotificationManager.Default.Show(notification);
    }

    /// Whether Windows lets the app show notifications.
    public static bool Allowed
    {
        get
        {
            try
            {
                return AppNotificationManager.Default.Setting == AppNotificationSetting.Enabled;
            }
            catch (Exception)
            {
                return true;
            }
        }
    }

    /// The night link of a notification click, from its arguments.
    public static string? Link(AppNotificationActivatedEventArgs args) =>
        args.Arguments.TryGetValue(NightArgument, out var link) ? link : null;

    /// The night link when this activation is a notification click.
    public static string? Link(AppActivationArguments activation) =>
        activation.Kind == ExtendedActivationKind.AppNotification && activation.Data is AppNotificationActivatedEventArgs args
            ? Link(args)
            : null;
}
