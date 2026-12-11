using AstroForecast.App.Services;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.Windows.AppLifecycle;

namespace AstroForecast.App;

/// The entry point (XAML's generated Main is off): `--evening-check` runs the alert check headless and exits; a
/// second launch, such as a notification click while the app is open, hands its activation to the running window.
public static class Program
{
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

    /// `--lang fr` (or de, nl, pt-BR, es, en-US) shows the app in that language for this run, for testing the
    /// translations without changing the Windows display language.
    public static string? Language { get; private set; }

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
