// windows/AstroForecast.App/Services/Notifications.cs
//
// Purpose:
//   Windows App SDK notifications: registration, showing the evening alert and handling clicks.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.ViewModels;
using Microsoft.Windows.AppLifecycle;
using Microsoft.Windows.AppNotifications;
using Microsoft.Windows.AppNotifications.Builder;

namespace AstroForecast.App.Services;

/// <summary>
/// Windows App SDK app notifications. The app is unpackaged, so every process registers at startup; a click carries the
/// night link (<c>NightLink</c>) back as the "night" argument.
/// </summary>
internal static class Notifications
{
    /// <summary>The notification argument that carries the night link.</summary>
    private const string NightArgument = "night";
    /// <summary>Guards <c>Pending</c> and <c>_handler</c>.</summary>
    private static readonly object Gate = new();
    /// <summary>Clicks that arrived before a handler was attached.</summary>
    private static readonly List<string?> Pending = [];
    /// <summary>Handles clicks once the window exists.</summary>
    private static Action<string?>? _handler;
    /// <summary>Whether this process has registered.</summary>
    private static bool _registered;

    /// <summary>
    /// Attaches the click handler, then registers, in the order Microsoft requires for unpackaged apps. Call it first
    /// thing in every process. Clicks that arrive before the window exists are kept for <c>OnInvoked</c>.
    /// </summary>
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

    /// <summary>
    /// Receives notification clicks in this process (on a background thread), starting with any that came early.
    /// </summary>
    /// <param name="handler">Handles a click's night link (null when it has none).</param>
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

    /// <summary>Hands a click to the handler, or keeps it until there is one.</summary>
    /// <param name="link">The night link, or null.</param>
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

    /// <summary>Removes the app's notification registration, for the uninstaller (<c>--unregister</c>).</summary>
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

    /// <summary>Shows an evening alert; a click opens its night.</summary>
    /// <param name="alert">The alert.</param>
    /// <exception cref="System.Runtime.InteropServices.COMException">Windows couldn't show it.</exception>
    public static void Show(EveningAlert alert)
    {
        var notification = new AppNotificationBuilder()
            .AddArgument(NightArgument, alert.Argument)
            .AddText(alert.Title)
            .AddText(alert.Body)
            .BuildNotification();
        AppNotificationManager.Default.Show(notification);
    }

    /// <summary>Whether Windows lets the app show notifications.</summary>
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

    /// <summary>The night link of a notification click, from its arguments.</summary>
    /// <param name="args">The click's arguments.</param>
    /// <returns>The link, or null.</returns>
    public static string? Link(AppNotificationActivatedEventArgs args) =>
        args.Arguments.TryGetValue(NightArgument, out var link) ? link : null;

    /// <summary>The night link when this activation is a notification click.</summary>
    /// <param name="activation">The activation.</param>
    /// <returns>The link, or null.</returns>
    public static string? Link(AppActivationArguments activation) =>
        activation.Kind == ExtendedActivationKind.AppNotification && activation.Data is AppNotificationActivatedEventArgs args
            ? Link(args)
            : null;
}
