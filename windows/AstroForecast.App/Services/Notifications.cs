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
    private static readonly object Gate = new();
    private static readonly List<string?> Pending = [];
    private static Action<string?>? _handler;
    private static bool _registered;

    /// Attaches the click handler, then registers, in the order Microsoft requires for unpackaged apps. Call it
    /// first thing in every process. Clicks that arrive before the window exists are kept for `OnInvoked`.
    public static void Register()
    {
        if (_registered) return;
        try
        {
            AppNotificationManager.Default.NotificationInvoked += (_, e) => Deliver(Link(e));
            AppNotificationManager.Default.Register();
            _registered = true;
        }
        catch (Exception)
        {
            // Notifications unavailable (e.g. blocked by policy): the app works without them.
        }
    }

    /// Receives notification clicks in this process (on a background thread), starting with any that came early.
    public static void OnInvoked(Action<string?> handler)
    {
        List<string?> early;
        lock (Gate)
        {
            _handler = handler;
            early = [.. Pending];
            Pending.Clear();
        }
        foreach (var link in early) handler(link);
    }

    private static void Deliver(string? link)
    {
        Action<string?>? handler;
        lock (Gate)
        {
            handler = _handler;
            if (handler is null) Pending.Add(link);
        }
        handler?.Invoke(link);
    }

    /// Removes the app's notification registration, for the uninstaller (`--unregister`).
    public static void UnregisterAll()
    {
        try
        {
            AppNotificationManager.Default.UnregisterAll();
        }
        catch (Exception)
        {
            // Nothing registered.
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
