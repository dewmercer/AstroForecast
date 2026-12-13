// windows/AstroForecast.App/Program.cs
//
// Purpose:
//   The app's entry point: the evening check, uninstall clean-up, single-instance redirection and the
//   --lang option.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.App.Services;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.Windows.AppLifecycle;

namespace AstroForecast.App;

/// <summary>
/// The entry point (XAML's generated Main is off): <c>--evening-check</c> runs the alert check headless and exits; a
/// second launch, such as a notification click while the app is open, hands its activation to the running window.
/// </summary>
public static class Program
{
    /// <summary>Starts the app: unregisters on uninstall, runs the evening check, hands a second launch to the running app, or opens the window.</summary>
    /// <param name="args">The command line: <c>--unregister</c>, <c>--evening-check</c>, <c>--lang &amp;lt;code&amp;gt;</c>.</param>
    /// <returns>0, or the evening check's exit code.</returns>
    [STAThread]
    private static int Main(string[] args)
    {
        WinRT.ComWrappersSupport.InitializeComWrappers();
        Language = LanguageArgument(args);

        if (args.Contains("--unregister"))
        {
            Notifications.UnregisterAll();  // run by the uninstaller
            return 0;
        }
        if (args.Contains("--evening-check")) return EveningCheckHost.Run();

        // Register before reading or redirecting the activation, so a notification click is seen as one.
        Notifications.Register();
        var main = AppInstance.FindOrRegisterForKey("main");
        if (!main.IsCurrent)
        {
            var activation = AppInstance.GetCurrent().GetActivatedEventArgs();
            Task.Run(() => main.RedirectActivationToAsync(activation).AsTask()).Wait();
            return 0;
        }

        Application.Start(_parameters =>
        {
            SynchronizationContext.SetSynchronizationContext(new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread()));
            _ = new App();
        });
        return 0;
    }

    /// <summary>
    /// <c>--lang fr</c> (or de, nl, pt-BR, es, en-US) shows the app in that language for this run, for testing the
    /// translations without changing the Windows display language.
    /// </summary>
    public static string? Language { get; private set; }

    /// <summary>Applies <c>--lang</c> to this run's cultures.</summary>
    /// <param name="args">The command line.</param>
    /// <returns>The culture's name, or null when there is no <c>--lang</c> or it names no known culture.</returns>
    private static string? LanguageArgument(string[] args)
    {
        var index = Array.IndexOf(args, "--lang");
        if (index < 0 || index + 1 >= args.Length) return null;
        try
        {
            var culture = System.Globalization.CultureInfo.GetCultureInfo(args[index + 1]);
            System.Globalization.CultureInfo.DefaultThreadCurrentCulture = culture;
            System.Globalization.CultureInfo.DefaultThreadCurrentUICulture = culture;
            System.Globalization.CultureInfo.CurrentCulture = culture;
            System.Globalization.CultureInfo.CurrentUICulture = culture;
            return culture.Name;
        }
        catch (System.Globalization.CultureNotFoundException)
        {
            return null;
        }
    }
}
