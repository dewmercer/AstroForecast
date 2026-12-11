using System.ComponentModel;
using AstroForecast.ViewModels;
using Microsoft.UI;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.Graphics;

namespace AstroForecast.App;

/// The main window: Mica, a custom title bar with the place picker, Refresh and Settings, the nights list and the
/// selected night's detail. Texts come from `IStrings` so they follow the String Catalogs.
public sealed partial class MainWindow : Window
{
    private readonly NightsViewModel _nights;
    private readonly AppStore _store;
    private readonly IStrings _strings;
    private bool _updatingPicker;

    /// Raised by the "Add a place" button in the no-place state and by Settings; the places UI handles it.
    public event EventHandler? AddPlaceRequested;
    public event EventHandler? SettingsRequested;

    public MainWindow(NightsViewModel nights, AppStore store, IStrings strings)
    {
        _nights = nights;
        _store = store;
        _strings = strings;
        InitializeComponent();

        Title = "AstroForecast";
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

        ToolTipService.SetToolTip(RefreshButton, strings["Refresh"]);
        ToolTipService.SetToolTip(SettingsButton, strings["Settings"]);
        AutomationName(RefreshButton, strings["Refresh"]);
        AutomationName(SettingsButton, strings["Settings"]);
        AutomationName(PlacePicker, strings["Place"]);
        LoadingText.Text = strings["Loading forecast…"];
        NoDarkHoursText.Text = strings["No dark hours tonight"];

        _nights.PropertyChanged += OnNightsChanged;
        _store.Changed += (_, _) => DispatcherQueue.TryEnqueue(UpdatePlaces);
        Root.Loaded += async (_, _) =>
        {
            UpdatePlaces();
            UpdateState();
            await LoadAsync(false);
        };
    }

    private static void AutomationName(UIElement element, string name) =>
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(element, name);

    private async Task LoadAsync(bool forceRefresh)
    {
        try
        {
            await _nights.LoadAsync(forceRefresh);
        }
        catch (Exception)
        {
            // The view model turns fetch failures into states; anything else leaves the screen as it was.
        }
    }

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

    private void SyncListSelection()
    {
        if (!ReferenceEquals(NightList.SelectedItem, _nights.SelectedNight)) NightList.SelectedItem = _nights.SelectedNight;
    }

    private void UpdateState()
    {
        var state = _nights.State;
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
                ShowMessage("", _strings["Add a place or allow location"], "", _strings["Add a place"]);
                break;
            default:
                MessagePanel.Visibility = Visibility.Collapsed;
                break;
        }
    }

    private void ShowMessage(string glyph, string title, string body, string action)
    {
        MessageIcon.Glyph = glyph;
        MessageTitle.Text = title;
        MessageBody.Text = body;
        MessageBody.Visibility = body.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        MessageAction.Content = action;
        MessagePanel.Visibility = Visibility.Visible;
    }

    /// The place picker lists the current location first, then the saved places.
    private void UpdatePlaces()
    {
        _updatingPicker = true;
        try
        {
            var places = _store.AllPlaces;
            PlacePicker.Items.Clear();
            foreach (var place in places)
                PlacePicker.Items.Add(new ComboBoxItem { Content = place.IsCurrentLocation ? "⌖  " + place.Name : place.Name, Tag = place.Id });
            var selected = _store.SelectedPlace;
            PlacePicker.SelectedIndex = selected is null ? -1 : places.ToList().FindIndex(p => p.Id == selected.Id);
            PlacePicker.PlaceholderText = _strings["No place"];
            PlacePicker.IsEnabled = places.Count > 0;
        }
        finally
        {
            _updatingPicker = false;
        }
    }

    private async void OnPlacePicked(object sender, SelectionChangedEventArgs e)
    {
        if (_updatingPicker || PlacePicker.SelectedItem is not ComboBoxItem { Tag: Guid id }) return;
        if (id == _store.SelectedPlace?.Id) return;
        try
        {
            await _nights.SelectPlaceAsync(id);
        }
        catch (Exception)
        {
            // States cover load failures.
        }
    }

    private void OnNightSelected(object sender, SelectionChangedEventArgs e)
    {
        if (NightList.SelectedItem is NightCardViewModel card && !ReferenceEquals(card, _nights.SelectedNight))
        {
            _nights.SelectedNight = card;
            // A night without dark hours isn't selectable: the view model kept the default.
            SyncListSelection();
        }
    }

    private async void OnRefresh(object sender, RoutedEventArgs e) => await LoadAsync(true);

    private void OnSettings(object sender, RoutedEventArgs e) => SettingsRequested?.Invoke(this, EventArgs.Empty);

    private async void OnMessageAction(object sender, RoutedEventArgs e)
    {
        if (_nights.State == NightsState.NoPlace) AddPlaceRequested?.Invoke(this, EventArgs.Empty);
        else await LoadAsync(false);
    }

    /// Reloads the screen after a settings change, without a fetch.
    public void Rebuild() => _nights.Rebuild();
}
