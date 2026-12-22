// windows/AstroForecast.App/Views/SettingsPage.cs
//
// Purpose:
//   The Settings and About pages.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Reflection;
using AstroForecast.ViewModels;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;

namespace AstroForecast.App.Views;

/// <summary>A page in the window's content area with a back button and a title.</summary>
internal abstract class BackPage : UserControl
{
    /// <summary>Raised by the back button, Escape or Alt+Left.</summary>
    public event EventHandler? BackRequested;

    /// <summary>Builds the header: a back button and the title.</summary>
    /// <param name="strings">The text lookup.</param>
    /// <param name="title">The page's title.</param>
    protected BackPage(IStrings strings, string title)
    {
        var header = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Margin = new Thickness(0, 0, 0, 8) };
        header.Children.Add(Cards.IconButton("", strings["Back"], (_, _) => BackRequested?.Invoke(this, EventArgs.Empty)));
        header.Children.Add(new TextBlock { Text = title, FontSize = 28, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center });
        Body.Children.Add(header);
        Content = new ScrollViewer
        {
            Content = new Grid { Children = { Body }, Padding = new Thickness(32, 8, 32, 32) },
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
        };
        KeyboardAccelerators.Add(Accelerator(Windows.System.VirtualKey.Escape));
        KeyboardAccelerators.Add(Accelerator(Windows.System.VirtualKey.Back, Windows.System.VirtualKeyModifiers.Menu));
    }

    /// <summary>The page's content, under the header.</summary>
    protected StackPanel Body { get; } = new() { MaxWidth = 860, HorizontalAlignment = HorizontalAlignment.Stretch };

    /// <summary>A keyboard shortcut that goes back.</summary>
    /// <param name="key">The key.</param>
    /// <param name="modifiers">Its modifier keys; none by default.</param>
    /// <returns>The accelerator.</returns>
    private Microsoft.UI.Xaml.Input.KeyboardAccelerator Accelerator(Windows.System.VirtualKey key,
        Windows.System.VirtualKeyModifiers modifiers = Windows.System.VirtualKeyModifiers.None)
    {
        var accelerator = new Microsoft.UI.Xaml.Input.KeyboardAccelerator { Key = key, Modifiers = modifiers };
        accelerator.Invoked += (_, e) =>
        {
            e.Handled = true;
            BackRequested?.Invoke(this, EventArgs.Empty);
        };
        return accelerator;
    }
}

/// <summary>
/// Settings: units, time display, coordinates, the Moon option, observing, the evening alert, places, reset and About.
/// </summary>
internal sealed class SettingsPage : BackPage
{
    /// <summary>Raised by "Manage places".</summary>
    public event EventHandler? ManagePlacesRequested;
    /// <summary>Raised by "About".</summary>
    public event EventHandler? AboutRequested;
    /// <summary>
    /// Raised after the settings were reset, so the window can show the page afresh with the default values.
    /// </summary>
    public event EventHandler? ResetCompleted;

    /// <summary>Builds the page from the settings and the alert's settings.</summary>
    /// <param name="settings">The display and observing settings.</param>
    /// <param name="alert">The evening alert's settings.</param>
    /// <param name="store">The app's saved state, followed for changes.</param>
    /// <param name="s">The text lookup.</param>
    public SettingsPage(SettingsViewModel settings, AlertSettingsViewModel alert, AppStore store, IStrings s) : base(s, s["Settings"])
    {
        Body.Children.Add(Cards.Section(s["Units"]));
        Body.Children.Add(Cards.Card("", s["Temperature"], null,
            Cards.Choice(settings.TemperatureOptions.Select(o => (o.Label, o.Value)).ToList(), settings.TemperatureUnit, v => settings.TemperatureUnit = v)));
        Body.Children.Add(Cards.Card("", s["Speed"], s["Speed applies to both surface wind and the jet stream."],
            Cards.Choice(settings.SpeedOptions.Select(o => (o.Label, o.Value)).ToList(), settings.SpeedUnit, v => settings.SpeedUnit = v)));

        Body.Children.Add(Cards.Section(s["Time"]));
        Body.Children.Add(Cards.Card("", s["Time display"], s["Local shows each place’s own time."],
            Cards.Choice(settings.TimeOptions.Select(o => (o.Label, o.Value!.Value)).ToList(), settings.TimeDisplay, v => settings.TimeDisplay = v)));
        Body.Children.Add(Cards.Card("", s["Clock"], null,
            Cards.Choice(settings.ClockOptions.Select(o => (o.Label, o.Value)).ToList(), settings.Clock, v => settings.Clock = v)));
        Body.Children.Add(Cards.Card("", s["Coordinates"], null,
            Cards.Choice(settings.CoordinateOptions.Select(o => (o.Label, o.Value!.Value)).ToList(), settings.CoordinateFormat, v => settings.CoordinateFormat = v)));

        Body.Children.Add(Cards.Card("\uE753", s["Weather model"],
            s["Best match picks the most suitable model for each place. Any other model is filled in from best match where it has no data."],
            Cards.Choice(settings.WeatherModelOptions.Select(o => (o.Label, o.Value)).ToList(), (AstroForecast.Core.OpenMeteo.WeatherModel?)settings.WeatherModel,
                v => settings.WeatherModel = v ?? AstroForecast.Core.OpenMeteo.WeatherModel.BestMatch)));

        Body.Children.Add(Cards.Section(s["Deep sky"]));
        var moon = new ToggleSwitch { IsOn = settings.IgnoreMoonForDeepSky, OnContent = "", OffContent = "", MinWidth = 0 };
        moon.Toggled += (_, _) => settings.IgnoreMoonForDeepSky = moon.IsOn;
        Body.Children.Add(Cards.Card("", s["Ignore the Moon for deep sky"],
            s["For narrowband imaging or when the Moon will be behind trees or buildings. Moon rows stay visible."], moon));

        var autoBortle = new ToggleSwitch { IsOn = settings.AutoBortle, OnContent = "", OffContent = "", MinWidth = 0 };
        autoBortle.Toggled += (_, _) => settings.AutoBortle = autoBortle.IsOn;
        Body.Children.Add(Cards.Card("\uEA80", s["Set Bortle class automatically"],
            s["Looks up each place’s sky brightness on lightpollutionmap.info. Classes you set yourself are never changed."], autoBortle));

        Body.Children.Add(Cards.Section(s["Observing"]));
        Body.Children.Add(ObservingSection(settings, s));

        Body.Children.Add(Cards.Section(s["Evening alert"]));
        Body.Children.Add(AlertSection(alert, settings, store, s));

        Body.Children.Add(Cards.Section(s["Places"]));
        var manage = new Button { Content = s["Manage places…"] };
        manage.Click += (_, _) => ManagePlacesRequested?.Invoke(this, EventArgs.Empty);
        Body.Children.Add(Cards.Card("", s["Places"], null, manage));

        Body.Children.Add(Cards.Section(s["Reset Settings"]));
        var reset = new Button { Content = s["Reset Settings"] };
        reset.Click += async (_, _) =>
        {
            var dialog = new ContentDialog
            {
                Title = s["Reset all settings to their defaults?"],
                Content = s["Your places and observing log are kept."],
                PrimaryButtonText = s["Reset Settings"],
                CloseButtonText = s["Cancel"],
                DefaultButton = ContentDialogButton.Close,
                XamlRoot = XamlRoot,
            };
            if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
            settings.ResetToDefaults();
            // The alert is off now: remove its scheduled task.
            alert.Sync();
            ResetCompleted?.Invoke(this, EventArgs.Empty);
        };
        Body.Children.Add(Cards.Card("\uE777", s["Reset Settings"], s["Your places and observing log are kept."], reset));

        Body.Children.Add(Cards.Section(s["About"]));
        var about = new Button { Content = s["About Astro Forecast"] };
        about.Click += (_, _) => AboutRequested?.Invoke(this, EventArgs.Empty);
        Body.Children.Add(Cards.Card("", "Astro Forecast", AboutPage.VersionText(s), about));
    }

    /// <summary>
    /// Up to two observation windows (each a start and end hour, with a remove button), ignoring twilight and the
    /// number of consecutive hours. The window cards are rebuilt after each add or remove.
    /// </summary>
    /// <param name="settings">The observing settings.</param>
    /// <param name="s">The text lookup.</param>
    /// <returns>The section.</returns>
    private static FrameworkElement ObservingSection(SettingsViewModel settings, IStrings s)
    {
        var section = new StackPanel();
        var windows = new StackPanel();
        /// <summary>Rebuilds the list of observation windows from the settings.</summary>
        void BuildWindows()
        {
            windows.Children.Clear();
            if (settings.ObservationWindows.Count == 0)
                windows.Children.Add(Cards.Card("\uE823", s["Observation windows"], s["All night"], null));
            for (var index = 0; index < settings.ObservationWindows.Count; index++)
            {
                var i = index;
                var window = settings.ObservationWindows[i];
                var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
                var start = Cards.Choice(settings.StartHourOptions, window.StartHour, h => settings.SetObservationWindow(i, startHour: h));
                start.MinWidth = 110;
                Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(start, s["Start"]);
                var end = Cards.Choice(settings.EndHourOptions, window.EndHour, h => settings.SetObservationWindow(i, endHour: h));
                end.MinWidth = 110;
                Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(end, s["End"]);
                row.Children.Add(start);
                row.Children.Add(new TextBlock { Text = "–", VerticalAlignment = VerticalAlignment.Center });
                row.Children.Add(end);
                row.Children.Add(Cards.IconButton("\uE74D", s["Remove observation window"], (_, _) =>
                {
                    settings.RemoveObservationWindow(i);
                    BuildWindows();
                }));
                windows.Children.Add(Cards.Card("\uE823", settings.WindowLabel(i), null, row));
            }
            if (settings.CanAddObservationWindow)
            {
                var add = new Button { Content = s["Add observation window"] };
                add.Click += (_, _) =>
                {
                    settings.AddObservationWindow();
                    BuildWindows();
                };
                windows.Children.Add(Cards.Card("\uE710", s["Add observation window"], null, add));
            }
        }
        BuildWindows();
        section.Children.Add(windows);

        var twilight = new ToggleSwitch { IsOn = settings.IgnoreTwilight, OnContent = "", OffContent = "", MinWidth = 0 };
        twilight.Toggled += (_, _) => settings.IgnoreTwilight = twilight.IsOn;
        section.Children.Add(Cards.Card("\uE708", s["Ignore twilight"], null, twilight));

        var hours = new NumberBox
        {
            Value = settings.ConsecutiveHours,
            Minimum = AstroForecast.Core.Forecast.NightRatingOptions.MinimumConsecutiveHours,
            Maximum = AstroForecast.Core.Forecast.NightRatingOptions.MaximumConsecutiveHours,
            SmallChange = 1,
            SpinButtonPlacementMode = NumberBoxSpinButtonPlacementMode.Inline,
            MinWidth = 120,
        };
        hours.ValueChanged += (_, e) =>
        {
            if (double.IsNaN(e.NewValue)) hours.Value = settings.ConsecutiveHours;
            else settings.ConsecutiveHours = (int)Math.Round(e.NewValue);
        };
        section.Children.Add(Cards.Card("\uE916", s["Consecutive hours"], null, hours));

        section.Children.Add(new TextBlock
        {
            Text = s["Nights are rated only within your windows, in each place’s own time, or all night without one. Ignoring twilight leaves out hours before full dark. With more than one consecutive hour, a night is rated by its best run of that many hours, and a window shorter than that is skipped."],
            FontSize = 12,
            TextWrapping = TextWrapping.Wrap,
            Foreground = Look.Secondary,
            Margin = new Thickness(2, 4, 2, 0),
        });
        return section;
    }

    /// <summary>The evening alert section: on/off, then the place, score, threshold, best night and time while it is on, and any scheduling error.</summary>
    /// <param name="alert">The evening alert's settings.</param>
    /// <param name="settings">The display settings, for the time picker's clock.</param>
    /// <param name="store">The app's saved state, followed for place and clock changes.</param>
    /// <param name="s">The text lookup.</param>
    /// <returns>The section.</returns>
    private static FrameworkElement AlertSection(AlertSettingsViewModel alert, SettingsViewModel settings, AppStore store, IStrings s)
    {
        var section = new StackPanel();
        var details = new StackPanel();

        if (!Services.Notifications.Allowed)
        {
            var open = new Button { Content = s["Open Settings"] };
            open.Click += async (_, _) => await Windows.System.Launcher.LaunchUriAsync(new Uri("ms-settings:notifications"));
            section.Children.Add(new InfoBar
            {
                IsOpen = true,
                IsClosable = false,
                Severity = InfoBarSeverity.Warning,
                Message = s["Notifications are off for Astro Forecast. To get the evening alert, allow notifications in Settings."],
                ActionButton = open,
                Margin = new Thickness(0, 0, 0, 4),
            });
        }

        // A failed change to the Task Scheduler task, shown until a later change succeeds.
        var failure = new InfoBar { IsClosable = false, Severity = InfoBarSeverity.Error };
        /// <summary>Shows the last scheduling error, or hides the bar when there is none.</summary>
        void ShowFailure()
        {
            failure.Message = alert.SchedulingError ?? "";
            failure.IsOpen = alert.SchedulingError is not null;
        }
        ShowFailure();
        System.ComponentModel.PropertyChangedEventHandler failureChanged = (_, e) =>
        {
            if (e.PropertyName is nameof(AlertSettingsViewModel.SchedulingError) or "" or null) ShowFailure();
        };
        alert.PropertyChanged += failureChanged;
        failure.Unloaded += (_, _) => alert.PropertyChanged -= failureChanged;
        section.Children.Add(failure);

        var enabled = new ToggleSwitch { IsOn = alert.Enabled, OnContent = "", OffContent = "", MinWidth = 0 };
        section.Children.Add(Cards.Card("", s["Evening alert"], s["The alert only fires while the PC is on and you’re signed in."], enabled));

        // Saved places can change while Settings is open (Manage places…): the place list is rebuilt when they do.
        var placeCard = new ContentControl { HorizontalContentAlignment = HorizontalAlignment.Stretch };
        var shown = new List<(string Label, Guid? Value)>();
        /// <summary>Rebuilds the place choice from the saved places.</summary>
        void BuildPlaces()
        {
            shown = alert.PlaceOptions.Select(o => (o.Label, o.Value)).ToList();
            placeCard.Content = Cards.Card("", s["Place"], null, Cards.Choice(shown, alert.PlaceId, v => alert.PlaceId = v));
        }
        BuildPlaces();
        details.Children.Add(placeCard);
        details.Children.Add(Cards.Card("", s["Score"], null,
            Cards.Choice(alert.KindOptions.Select(o => (o.Label, o.Value!.Value)).ToList(), alert.ScoreKind, v => alert.ScoreKind = v)));
        details.Children.Add(Cards.Card("", s["At least"], null,
            Cards.Choice(alert.ThresholdOptions.Select(o => (o.Label, o.Value!.Value)).ToList(), alert.Threshold, v => alert.Threshold = v)));
        /// <summary>The time picker's clock identifier.</summary>
        /// <param name="settings">The settings, for the clock format.</param>
        /// <returns>"12HourClock" or "24HourClock".</returns>
        static string ClockId(SettingsViewModel settings) => settings.Uses12HourClock ? "12HourClock" : "24HourClock";
        var time = new TimePicker { SelectedTime = alert.Time, MinuteIncrement = 1, ClockIdentifier = ClockId(settings) };
        time.SelectedTimeChanged += (_, e) =>
        {
            if (e.NewTime is { } value) alert.Time = value;
        };
        details.Children.Add(Cards.Card("", s["Time"], null, time));
        var bestNight = new ToggleSwitch { IsOn = alert.BestNightOfWeek, OnContent = "", OffContent = "", MinWidth = 0 };
        bestNight.Toggled += (_, _) => alert.BestNightOfWeek = bestNight.IsOn;
        details.Children.Add(Cards.Card("\uE787", s["Best night this week"], s["When a night in the coming week beats tonight"], bestNight));
        section.Children.Add(details);

        details.Visibility = alert.Enabled ? Visibility.Visible : Visibility.Collapsed;
        enabled.Toggled += (_, _) =>
        {
            alert.Enabled = enabled.IsOn;
            details.Visibility = enabled.IsOn ? Visibility.Visible : Visibility.Collapsed;
        };

        EventHandler changed = (_, _) => section.DispatcherQueue.TryEnqueue(() =>
        {
            if (!alert.PlaceOptions.Select(o => (o.Label, o.Value)).SequenceEqual(shown)) BuildPlaces();
            if (time.ClockIdentifier != ClockId(settings)) time.ClockIdentifier = ClockId(settings);
        });
        store.Changed += changed;
        section.Unloaded += (_, _) => store.Changed -= changed;
        return section;
    }
}

/// <summary>What the scores mean, the data sources with their licences, and the version.</summary>
internal sealed class AboutPage : BackPage
{
    /// <summary>Builds the page: how the scores work, the data sources and the version.</summary>
    /// <param name="s">The text lookup.</param>
    public AboutPage(IStrings s) : base(s, s["About Astro Forecast"])
    {
        Body.Children.Add(Cards.Section(s["What it does and how"]));
        var how = new StackPanel { Spacing = 12, Padding = new Thickness(16) };
        foreach (var key in new[]
                 {
                     "Astro Forecast gives each night two scores from 1 (Bad) to 5 (Excellent). Planetary is about steadiness, the “seeing” that sharpens planets, the Moon and double stars. Deep sky is about clouds, smoke and haze, transparency and darkness, including how bright the Moon is and how long it is up. You can tell deep sky to ignore the Moon in Settings.",
                     "Each score comes with a best window: the longest stretch of the night at or near its best, so a clear spell before dawn isn’t hidden by a cloudy evening.",
                     "Seeing is estimated from the jet-stream speed, the wind shear between altitude layers, how the temperature is layered, and the surface wind. Stronger winds and shear mean more turbulent air.",
                     "Forecasts get less certain further ahead. From the fourth night on they are faded and marked low confidence.",
                     "These scores are a forecast heuristic, not a measurement. Use them to decide whether a night is worth setting up for, then trust what you see at the eyepiece.",
                 })
            how.Children.Add(new TextBlock { Text = s[key], TextWrapping = TextWrapping.Wrap });
        Body.Children.Add(Cards.Frame(how));

        Body.Children.Add(Cards.Section(s["Data sources"]));
        var sources = new StackPanel { Spacing = 10, Padding = new Thickness(16) };
        sources.Children.Add(Linked(s["Weather data by Open-Meteo.com"], "https://open-meteo.com/",
            s["Licensed under CC BY 4.0"], "https://creativecommons.org/licenses/by/4.0/"));
        sources.Children.Add(Plain(s["Air quality: contains modified Copernicus Atmosphere Monitoring Service information, via the Open-Meteo Air Quality API."]));
        sources.Children.Add(Plain(s["Place search: Open-Meteo Geocoding API, based on GeoNames data, CC BY 4.0."]));
        sources.Children.Add(Linked(s["Light pollution: sky brightness from the World Atlas of Artificial Night Sky Brightness (Falchi et al., 2016), via lightpollutionmap.info."],
            "https://www.lightpollutionmap.info/"));
        sources.Children.Add(Plain(s["Sun and Moon positions computed with algorithms from Jean Meeus, Astronomical Algorithms."]));
        sources.Children.Add(Plain(s["Planet positions computed from approximate orbital elements by NASA’s Jet Propulsion Laboratory (JPL)."]));
        sources.Children.Add(Plain(s["Meteor shower dates and rates based on the International Meteor Organization (IMO) calendar."]));
        Body.Children.Add(Cards.Frame(sources));

        Body.Children.Add(Cards.Section(s["Version"]));
        var version = new StackPanel { Spacing = 6, Padding = new Thickness(16) };
        version.Children.Add(Plain(VersionText(s)));
        version.Children.Add(Plain(s["Open source under the MIT License"]));
        Body.Children.Add(Cards.Frame(version));
    }

    /// <summary>"1.0.0 (build 1a2b3c4)": the version, and the commit CI built it from when known.</summary>
    /// <param name="s">The text lookup.</param>
    /// <returns>The version text.</returns>
    public static string VersionText(IStrings s)
    {
        var assembly = typeof(AboutPage).Assembly;
        var informational = assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion ?? "1.0.0";
        var parts = informational.Split('+', 2);
        var build = parts.Length > 1 ? parts[1][..Math.Min(7, parts[1].Length)] : null;
        return build is null ? parts[0] : AppleFormat.Apply(s["%@ (build %@)"], parts[0], build);
    }

    /// <summary>A wrapping paragraph.</summary>
    /// <param name="text">The text.</param>
    /// <returns>The paragraph.</returns>
    private static TextBlock Plain(string text) => new() { Text = text, TextWrapping = TextWrapping.Wrap };

    /// <summary>A source's text as one link.</summary>
    /// <param name="text">The source's name.</param>
    /// <param name="url">The source's address.</param>
    /// <returns>The paragraph.</returns>
    private static TextBlock Linked(string text, string url)
    {
        var block = new TextBlock { TextWrapping = TextWrapping.Wrap };
        var link = new Hyperlink { NavigateUri = new Uri(url) };
        link.Inlines.Add(new Run { Text = text });
        block.Inlines.Add(link);
        return block;
    }

    /// <summary>A source's link, then its licence's link.</summary>
    /// <param name="text">The source's name.</param>
    /// <param name="url">The source's address.</param>
    /// <param name="licence">The licence's name.</param>
    /// <param name="licenceUrl">The licence's address.</param>
    /// <returns>The paragraph.</returns>
    private static TextBlock Linked(string text, string url, string licence, string licenceUrl)
    {
        var block = new TextBlock { TextWrapping = TextWrapping.Wrap };
        var link = new Hyperlink { NavigateUri = new Uri(url) };
        link.Inlines.Add(new Run { Text = text });
        block.Inlines.Add(link);
        block.Inlines.Add(new Run { Text = " · " });
        var licenceLink = new Hyperlink { NavigateUri = new Uri(licenceUrl) };
        licenceLink.Inlines.Add(new Run { Text = licence });
        block.Inlines.Add(licenceLink);
        return block;
    }
}
