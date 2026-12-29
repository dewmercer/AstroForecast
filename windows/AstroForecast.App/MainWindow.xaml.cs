// windows/AstroForecast.App/MainWindow.xaml.cs
//
// Purpose:
//   The main window's code: loading forecasts, the place picker, keyboard shortcuts, dialogs, Settings
//   and night links.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.ComponentModel;
using AstroForecast.App.Views;
using AstroForecast.Core.Models;
using AstroForecast.ViewModels;
using Microsoft.UI;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.Graphics;
using Windows.System;

namespace AstroForecast.App;

/// <summary>
/// The main window: Mica, a custom title bar with the place picker, Refresh and Settings, the nights list and the
/// selected night's detail; Settings and About replace the nights while open. Texts come from <c>IStrings</c> so they
/// follow the String Catalogs.
/// </summary>
public sealed partial class MainWindow : Window
{
    /// <summary>The picker item that opens Manage places.</summary>
    private const string ManageTag = "manage";
    /// <summary>How often the first night's title is checked against the clock: 15 seconds.</summary>
    private static readonly TimeSpan ClockInterval = TimeSpan.FromSeconds(15);
    /// <summary>Checks the first night's title while the window is open, so it changes to "This Morning" at midnight.</summary>
    private readonly Microsoft.UI.Dispatching.DispatcherQueueTimer _clock;
    /// <summary>The nights and the selected night's detail.</summary>
    private readonly NightsViewModel _nights;
    /// <summary>The places and the location.</summary>
    private readonly PlacesViewModel _places;
    /// <summary>The display and observing settings.</summary>
    private readonly SettingsViewModel _settings;
    /// <summary>The evening alert's settings.</summary>
    private readonly AlertSettingsViewModel _alert;
    /// <summary>The observing log.</summary>
    private readonly LogViewModel _log;
    /// <summary>Makes an add-place view model for each dialog.</summary>
    private readonly Func<AddPlaceViewModel> _addPlace;
    /// <summary>The app's saved state.</summary>
    private readonly AppStore _store;
    /// <summary>The text lookup.</summary>
    private readonly IStrings _strings;
    /// <summary>Looks up places' Bortle classes (lightpollutionmap.info).</summary>
    private readonly AutoBortle _autoBortle;
    /// <summary>Whether "Set Bortle class automatically" was on at the last store change, to spot it being turned on.</summary>
    private bool _autoBortleWasOn;
    /// <summary>Whether the picker is being changed in code (so its events are ignored), and whether a dialog is open.</summary>
    private bool _updatingPicker, _dialogOpen;
    /// <summary>
    /// The picker's rows as last built, so a store change that leaves the places alone (picking one, a setting) only
    /// moves the selection instead of rebuilding the items mid-selection.
    /// </summary>
    private List<string> _pickerRows = [];
    /// <summary>
    /// The place whose forecast is loaded or loading, to tell a place change (reload) from a settings change (rebuild).
    /// </summary>
    private Place? _shownPlace;

    /// <summary>Builds the window: Mica, the title bar, labels, keyboard shortcuts and change handlers; the first load starts when it has loaded.</summary>
    /// <param name="nights">The nights view model.</param>
    /// <param name="places">The places view model.</param>
    /// <param name="settings">The display and observing settings.</param>
    /// <param name="alert">The evening alert's settings.</param>
    /// <param name="addPlace">Makes an add-place view model for each dialog.</param>
    /// <param name="store">The app's saved state.</param>
    /// <param name="strings">The text lookup.</param>
    /// <param name="log">The observing log's view model.</param>
    /// <param name="autoBortle">Looks up places' Bortle classes.</param>
    public MainWindow(NightsViewModel nights, PlacesViewModel places, SettingsViewModel settings, AlertSettingsViewModel alert,
        Func<AddPlaceViewModel> addPlace, AppStore store, IStrings strings, LogViewModel log, AutoBortle autoBortle)
    {
        _autoBortle = autoBortle;
        _autoBortleWasOn = store.Settings.AutoBortle;
        _log = log;
        _nights = nights;
        _places = places;
        _settings = settings;
        _alert = alert;
        _addPlace = addPlace;
        _store = store;
        _strings = strings;
        InitializeComponent();

        Title = "Astro Forecast";
        SystemBackdrop = new MicaBackdrop();
        ExtendsContentIntoTitleBar = true;
        SetTitleBar(TitleBarDrag);
        AppWindow.TitleBar.ButtonBackgroundColor = Colors.Transparent;
        AppWindow.TitleBar.ButtonInactiveBackgroundColor = Colors.Transparent;
        AppWindow.Resize(new SizeInt32(1180, 780));
        if (AppWindow.Presenter is OverlappedPresenter presenter)
        {
            presenter.PreferredMinimumWidth = 760;
            presenter.PreferredMinimumHeight = 540;
        }
        var icon = Path.Combine(AppContext.BaseDirectory, "Assets", "AstroForecast.ico");
        if (File.Exists(icon)) AppWindow.SetIcon(icon);

        ToolTipService.SetToolTip(RefreshButton, strings["Refresh"] + " (F5)");
        ToolTipService.SetToolTip(SettingsButton, strings["Settings"]);
        AutomationName(RefreshButton, strings["Refresh"]);
        AutomationName(SettingsButton, strings["Settings"]);
        ToolTipService.SetToolTip(LogButton, strings["Observing log"]);
        AutomationName(LogButton, strings["Observing log"]);
        Detail.CopyLabel = strings["Copy forecast"];
        AutomationName(PlacePicker, strings["Place"]);
        LoadingText.Text = strings["Loading forecast…"];
        NoDarkHoursText.Text = strings["No dark hours tonight"];

        Accelerator(VirtualKey.N, VirtualKeyModifiers.Control, () => _ = AddPlaceAsync());
        Accelerator(VirtualKey.F5, VirtualKeyModifiers.None, () => _ = LoadAsync(true));
        Accelerator(VirtualKey.R, VirtualKeyModifiers.Control, () => _ = LoadAsync(true));

        _nights.PropertyChanged += OnNightsChanged;
        _places.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName is nameof(PlacesViewModel.LocationMessage) or nameof(PlacesViewModel.IsSettlingLocation)) UpdateState();
        };
        MessageSecondary.Content = strings["Open Settings"];
        LightPollutionBar.Message = strings["The sky brightness for this place couldn’t be downloaded, so the deep-sky score isn’t adjusted for light pollution."];
        LightPollutionBar.CloseButtonClick += (_, _) => _autoBortle.DismissNotice();
        _autoBortle.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(AutoBortle.FailureNotice))
                DispatcherQueue.TryEnqueue(() => LightPollutionBar.IsOpen = _autoBortle.FailureNotice);
        };
        _clock = DispatcherQueue.CreateTimer();
        _clock.Interval = ClockInterval;
        _clock.Tick += (_, _) => _nights.UpdateForTime();
        _clock.Start();
        Closed += (_, _) => _clock.Stop();
        _store.Changed += (_, _) => DispatcherQueue.TryEnqueue(OnStoreChanged);
        Root.Loaded += async (_, _) =>
        {
            UpdatePlaces();
            UpdateState();
            var startup = LoadAsync(false);
            await _places.RefreshLocationAsync();  // A new fix reloads through OnStoreChanged.
            await startup;
            await ShowLocationNoticeAsync();
        };
    }

    /// <summary>Sets an element's screen-reader name.</summary>
    /// <param name="element">The element.</param>
    /// <param name="name">The name read out.</param>
    private static void AutomationName(UIElement element, string name) =>
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(element, name);

    /// <summary>Adds a window-wide keyboard shortcut.</summary>
    /// <param name="key">The key.</param>
    /// <param name="modifiers">Its modifier keys.</param>
    /// <param name="action">What it does.</param>
    private void Accelerator(VirtualKey key, VirtualKeyModifiers modifiers, Action action)
    {
        var accelerator = new KeyboardAccelerator { Key = key, Modifiers = modifiers };
        accelerator.Invoked += (_, e) =>
        {
            e.Handled = true;
            action();
        };
        Root.KeyboardAccelerators.Add(accelerator);
    }

    /// <summary>Loads the selected place's forecast; failures show as states.</summary>
    /// <param name="forceRefresh">True for a manual refresh.</param>
    private async Task LoadAsync(bool forceRefresh)
    {
        _shownPlace = _store.SelectedPlace;
        // Looks up Bortle classes alongside the forecast; a failed lookup never holds up the forecast.
        var lookup = _autoBortle.UpdateAllAsync();
        try
        {
            await _nights.LoadAsync(forceRefresh);
        }
        catch (Exception)
        {
            // The view model turns fetch failures into states; anything else leaves the screen as it was.
        }
        await lookup;
    }

    /// <summary>
    /// A different place, the current location moving or another weather model reloads; anything else (units, time
    /// display, the Moon option, renames) rebuilds the nights already loaded.
    /// </summary>
    private void OnStoreChanged()
    {
        UpdatePlaces();
        // Turning "Set Bortle class automatically" on looks up the places that have no class.
        var autoBortleOn = _store.Settings.AutoBortle;
        if (autoBortleOn && !_autoBortleWasOn) _ = _autoBortle.UpdateAllAsync();
        _autoBortleWasOn = autoBortleOn;
        var selected = _store.SelectedPlace;
        if (selected?.Id != _shownPlace?.Id || selected?.Coordinate != _shownPlace?.Coordinate || _nights.NeedsLoad) _ = LoadAsync(false);
        else _nights.Rebuild();
    }

    /// <summary>Updates the window after a change in the nights view model.</summary>
    /// <param name="sender">The control that raised the event.</param>
    /// <param name="e">The event's data.</param>
    private void OnNightsChanged(object? sender, PropertyChangedEventArgs e)
    {
        switch (e.PropertyName)
        {
            case nameof(NightsViewModel.Nights):
                NightList.ItemsSource = _nights.Nights;
                SyncListSelection();
                break;
            case nameof(NightsViewModel.SelectedNight):
                SyncListSelection();
                break;
            case nameof(NightsViewModel.Detail):
                Detail.Model = _nights.Detail;
                DetailScroller.ChangeView(null, 0, null, true);
                break;
            case nameof(NightsViewModel.IsRefreshing):
                RefreshRing.IsActive = _nights.IsRefreshing;
                RefreshRing.Visibility = _nights.IsRefreshing ? Visibility.Visible : Visibility.Collapsed;
                RefreshIcon.Visibility = _nights.IsRefreshing ? Visibility.Collapsed : Visibility.Visible;
                break;
            case nameof(NightsViewModel.Place):
            case nameof(NightsViewModel.Places):
                UpdatePlaces();
                break;
            default:
                UpdateState();
                break;
        }
    }

    /// <summary>Selects the night shown in the list.</summary>
    private void SyncListSelection()
    {
        if (!ReferenceEquals(NightList.SelectedItem, _nights.SelectedNight)) NightList.SelectedItem = _nights.SelectedNight;
    }

    /// <summary>Shows the panes, message, loading and stale banner for the state.</summary>
    private void UpdateState()
    {
        var state = _nights.State;
        // No place yet, but the location is being read or the notice is about to add one: don't ask for one.
        if (state == NightsState.NoPlace && (_places.IsSettlingLocation || _places.NeedsLocationNotice)) state = NightsState.Loading;
        var listed = state is NightsState.Forecast or NightsState.NoDarkHours;
        ListPane.Visibility = DetailPane.Visibility = listed ? Visibility.Visible : Visibility.Collapsed;
        DetailScroller.Visibility = state == NightsState.Forecast ? Visibility.Visible : Visibility.Collapsed;
        NoDarkHoursText.Visibility = state == NightsState.NoDarkHours ? Visibility.Visible : Visibility.Collapsed;
        LoadingPanel.Visibility = state == NightsState.Loading ? Visibility.Visible : Visibility.Collapsed;
        NightList.Opacity = _nights.IsDimmed ? 0.5 : 1;
        StaleBar.IsOpen = _nights.IsStale;
        StaleBar.Message = _nights.StaleBanner ?? "";

        switch (state)
        {
            case NightsState.Unavailable:
                ShowMessage("", _strings["Couldn’t load the forecast"], _nights.ErrorMessage ?? "", _strings["Retry"]);
                break;
            case NightsState.NoPlace:
                ShowMessage("", _strings["Add a place or allow location"], _places.LocationMessage ?? "", _strings["Add a place"]);
                // Location access is off: offer the Windows location settings too.
                MessageSecondary.Visibility = _places.LocationMessage is null ? Visibility.Collapsed : Visibility.Visible;
                break;
            default:
                MessagePanel.Visibility = Visibility.Collapsed;
                break;
        }
    }

    /// <summary>Shows the message panel instead of the nights.</summary>
    /// <param name="glyph">The Segoe Fluent Icons glyph.</param>
    /// <param name="title">The message's title.</param>
    /// <param name="body">The message's text, or empty.</param>
    /// <param name="action">The button's label.</param>
    private void ShowMessage(string glyph, string title, string body, string action)
    {
        MessageSecondary.Visibility = Visibility.Collapsed;
        MessageIcon.Glyph = glyph;
        MessageTitle.Text = title;
        MessageBody.Text = body;
        MessageBody.Visibility = body.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        MessageAction.Content = action;
        MessagePanel.Visibility = Visibility.Visible;
    }

    /// <summary>
    /// The place picker lists the current location first, then the saved places, then "Manage places…".
    /// </summary>
    private void UpdatePlaces()
    {
        var places = _store.AllPlaces;
        var rows = places.Select(p => $"{p.Id}|{p.IsCurrentLocation}|{p.Name}").ToList();
        if (rows.SequenceEqual(_pickerRows) && PlacePicker.Items.Count > 0)
        {
            SelectShownPlace();
            return;
        }
        _pickerRows = rows;
        _updatingPicker = true;
        try
        {
            PlacePicker.Items.Clear();
            foreach (var place in places)
                PlacePicker.Items.Add(new ComboBoxItem { Content = place.IsCurrentLocation ? "⌖  " + place.Name : place.Name, Tag = place.Id });
            PlacePicker.Items.Add(new ComboBoxItem { Content = _strings["Manage places…"], Tag = ManageTag });
            PlacePicker.PlaceholderText = _strings["No place"];
        }
        finally
        {
            _updatingPicker = false;
        }
        SelectShownPlace();
    }

    /// <summary>Puts the picker on the place shown, without touching its items.</summary>
    private void SelectShownPlace()
    {
        _updatingPicker = true;
        try
        {
            var selected = _store.SelectedPlace;
            PlacePicker.SelectedIndex = selected is null ? -1 : _store.AllPlaces.ToList().FindIndex(p => p.Id == selected.Id);
        }
        finally
        {
            _updatingPicker = false;
        }
    }

    /// <summary>Shows the place picked, or opens Manage places for its last item.</summary>
    /// <param name="sender">The control that raised the event.</param>
    /// <param name="e">The event's data.</param>
    private void OnPlacePicked(object sender, SelectionChangedEventArgs e)
    {
        if (_updatingPicker || PlacePicker.SelectedItem is not ComboBoxItem item) return;
        if (Equals(item.Tag, ManageTag))
        {
            // Clearing the picker's items while its dropdown closes crashes WinUI (0x8000FFFF), so only move the
            // selection back to the place shown, once this selection change has finished, then open the dialog.
            DispatcherQueue.TryEnqueue(async () =>
            {
                SelectShownPlace();
                await ManagePlacesAsync();
            });
            return;
        }
        if (item.Tag is not Guid id || id == _store.SelectedPlace?.Id) return;
        _store.SelectedPlaceId = id;  // Reloads through OnStoreChanged.
    }

    /// <summary>Shows the night picked in the list.</summary>
    /// <param name="sender">The control that raised the event.</param>
    /// <param name="e">The event's data.</param>
    private void OnNightSelected(object sender, SelectionChangedEventArgs e)
    {
        if (NightList.SelectedItem is NightCardViewModel card && !ReferenceEquals(card, _nights.SelectedNight))
        {
            _nights.SelectedNight = card;
            // A night without dark hours isn't selectable: the view model kept the default.
            SyncListSelection();
        }
    }

    /// <summary>Refreshes the forecast.</summary>
    /// <param name="sender">The control that raised the event.</param>
    /// <param name="e">The event's data.</param>
    private async void OnRefresh(object sender, RoutedEventArgs e) => await LoadAsync(true);

    /// <summary>Opens Settings.</summary>
    /// <param name="sender">The control that raised the event.</param>
    /// <param name="e">The event's data.</param>
    private void OnSettings(object sender, RoutedEventArgs e) => ShowSettings();

    /// <summary>Opens the observing log.</summary>
    /// <param name="sender">The control that raised the event.</param>
    /// <param name="e">The event's data.</param>
    private async void OnLog(object sender, RoutedEventArgs e)
    {
        await ShowLogAsync();
        await ShowLocationNoticeAsync();
    }

    /// <summary>The log; a new entry starts from the night on screen.</summary>
    private async Task ShowLogAsync()
    {
        while (!_dialogOpen)
        {
            _dialogOpen = true;
            Core.Log.LogEntry? edit = null;
            var isNew = false;
            try
            {
                var dialog = new LogDialog(_log, _strings, Root.XamlRoot);
                await dialog.ShowAsync();
                if (dialog.NewRequested)
                {
                    isNew = true;
                    edit = LogViewModel.Draft(_nights.Detail?.Night, _shownPlace,
                        DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0);
                }
                else if (dialog.EditRequested is { } id)
                {
                    edit = _log.Entry(id);
                }
                if (edit is null) return;
                await new LogEntryDialog(_log, edit, isNew, _strings, Root.XamlRoot).ShowAsync();
            }
            finally
            {
                _dialogOpen = false;
            }
        }
    }

    /// <summary>Opens Windows' location privacy settings.</summary>
    /// <param name="sender">The control that raised the event.</param>
    /// <param name="e">The event's data.</param>
    private async void OnOpenLocationSettings(object sender, RoutedEventArgs e) =>
        await Launcher.LaunchUriAsync(new Uri("ms-settings:privacy-location"));

    /// <summary>The message's button: Add a place when there is none, otherwise Retry.</summary>
    /// <param name="sender">The control that raised the event.</param>
    /// <param name="e">The event's data.</param>
    private async void OnMessageAction(object sender, RoutedEventArgs e)
    {
        if (_nights.State == NightsState.NoPlace) await AddPlaceAsync();
        else await LoadAsync(false);
    }

    /// <summary>Shows the Settings page, wiring its links to Manage places, About and reset.</summary>
    private void ShowSettings()
    {
        var page = new SettingsPage(_settings, _alert, _store, _strings);
        page.ManagePlacesRequested += async (_, _) => await ManagePlacesAsync();
        page.AboutRequested += (_, _) =>
        {
            var about = new AboutPage(_strings);
            about.BackRequested += (_, _) => ShowSettings();
            ShowPage(about);
        };
        page.ResetCompleted += (_, _) => ShowSettings();
        page.BackRequested += (_, _) => HidePage();
        ShowPage(page);
    }

    /// <summary>
    /// Opens a night link (a notification click) on its place and night, bringing the window forward.
    /// </summary>
    /// <param name="link">The night link, or null.</param>
    public void OpenLink(string? link)
    {
        if (AppWindow.Presenter is OverlappedPresenter { State: OverlappedPresenterState.Minimized } presenter) presenter.Restore();
        Activate();
        if (NightLink.Parse(link) is not { } night) return;
        HidePage();
        _shownPlace = _store.AllPlaces.FirstOrDefault(p => p.Id == night.PlaceId) ?? _shownPlace;
        _ = OpenNightAsync(night.PlaceId, night.Date);
    }

    /// <summary>Shows a night; load failures show as states.</summary>
    /// <param name="placeId">The place's id.</param>
    /// <param name="date">The night's evening date.</param>
    private async Task OpenNightAsync(Guid placeId, NodaTime.LocalDate date)
    {
        try
        {
            await _nights.OpenNightAsync(placeId, date);
        }
        catch (Exception)
        {
            // States cover load failures.
        }
    }

    /// <summary>Shows a page in place of the nights.</summary>
    /// <param name="page">The page.</param>
    private void ShowPage(BackPage page)
    {
        PageHost.Children.Clear();
        PageHost.Children.Add(page);
        PageHost.Visibility = Visibility.Visible;
        MainContent.Visibility = Visibility.Collapsed;
    }

    /// <summary>Closes the page and shows the nights again.</summary>
    private void HidePage()
    {
        PageHost.Children.Clear();
        PageHost.Visibility = Visibility.Collapsed;
        MainContent.Visibility = Visibility.Visible;
    }

    /// <summary>The Places dialog; "Add a place" then opens the add-place dialog.</summary>
    private async Task ManagePlacesAsync()
    {
        if (_dialogOpen) return;
        _dialogOpen = true;
        bool add;
        try
        {
            _ = _places.RefreshLocationAsync();
            var dialog = new PlacesDialog(_places, _strings, Root.XamlRoot);
            await dialog.ShowAsync();
            add = dialog.AddRequested;
        }
        finally
        {
            _dialogOpen = false;
        }
        if (add) await AddPlaceAsync();
        else await ShowLocationNoticeAsync();
    }

    /// <summary>
    /// With location access refused and no places, explains that places have to be added by hand, then adds Rome. Runs at
    /// launch and after every other dialog, since only one can be open at a time.
    /// </summary>
    private async Task ShowLocationNoticeAsync()
    {
        if (_dialogOpen || !_places.NeedsLocationNotice) return;
        _dialogOpen = true;
        try
        {
            await new LocationNoticeDialog(_strings, Root.XamlRoot).ShowAsync();
        }
        finally
        {
            _dialogOpen = false;
        }
        _places.ContinueWithoutLocation();  // Loads through OnStoreChanged.
    }

    /// <summary>The add-place dialog; a place added while Settings is open closes Settings to show it.</summary>
    private async Task AddPlaceAsync()
    {
        if (_dialogOpen) return;
        _dialogOpen = true;
        try
        {
            await new AddPlaceDialog(_addPlace(), _strings, Root.XamlRoot).ShowAsync();
        }
        finally
        {
            _dialogOpen = false;
        }
        if (PageHost.Visibility == Visibility.Visible && _store.SelectedPlace?.Id != _shownPlace?.Id) HidePage();
        await ShowLocationNoticeAsync();
    }
}
