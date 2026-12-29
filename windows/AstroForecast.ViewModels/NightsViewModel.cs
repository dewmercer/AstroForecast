// windows/AstroForecast.ViewModels/NightsViewModel.cs
//
// Purpose:
//   The main window's state: the selected place's nights, the selected night and freshness.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Forecast;
using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.Core.Seeing;
using CommunityToolkit.Mvvm.ComponentModel;

namespace AstroForecast.ViewModels;

/// <summary>What the main window shows.</summary>
public enum NightsState
{
    /// <summary>The forecast is loading.</summary>
    Loading,
    /// <summary>Nights are listed and one with dark hours is shown in detail.</summary>
    Forecast,
    /// <summary>Nights are listed, but none has dark hours left (e.g. the midnight sun).</summary>
    NoDarkHours,
    /// <summary>The forecast failed and there is no saved copy; <c>ErrorMessage</c> says why.</summary>
    Unavailable,
    /// <summary>No current location and no saved place.</summary>
    NoPlace,
}

/// <summary>
/// The main window's state: the selected place's nights, the selected night's detail, and freshness. A port of the Mac
/// <c>ForecastViewModel</c>.
/// </summary>
public sealed class NightsViewModel : ObservableObject
{
    /// <summary>Fetches and caches forecasts.</summary>
    private readonly OpenMeteoClient _client;
    /// <summary>The app's saved state.</summary>
    private readonly AppStore _store;
    /// <summary>The text lookup.</summary>
    private readonly IStrings _strings;
    /// <summary>The PC's culture and clock.</summary>
    private readonly DisplayContext _display;
    /// <summary>The current time, Unix seconds (replaceable in tests).</summary>
    private readonly Func<double> _now;
    /// <summary>Cancels the load in flight.</summary>
    private CancellationTokenSource? _load;
    /// <summary>The forecast and place the nights on screen were built from.</summary>
    private (ForecastBundle Bundle, Place Place)? _source;

    /// <summary>The weather model the nights on screen came from.</summary>
    public WeatherModel ShownModel { get; private set; } = WeatherModel.BestMatch;

    /// <summary>Whether the chosen weather model differs from the one on screen, so a rebuild is not enough.</summary>
    public bool NeedsLoad => _source is not null && ShownModel != _store.Settings.WeatherModel;
    /// <summary>A night to select once its place's forecast is in (from a notification or link).</summary>
    private (Guid PlaceId, NodaTime.LocalDate Date)? _pendingNight;

    /// <summary>What the screen shows.</summary>
    private NightsState _state = NightsState.Loading;
    /// <summary>Backs <c>Nights</c>.</summary>
    private IReadOnlyList<NightCardViewModel> _nights = [];
    /// <summary>Backs <c>SelectedNight</c>.</summary>
    private NightCardViewModel? _selectedNight;
    /// <summary>Backs <c>Detail</c>.</summary>
    private NightDetailViewModel? _detail;
    /// <summary>Back <c>IsStale</c>, <c>IsDimmed</c> and <c>IsRefreshing</c>.</summary>
    private bool _isStale, _isDimmed, _isRefreshing;
    /// <summary>Back <c>StaleBanner</c> and <c>ErrorMessage</c>.</summary>
    private string? _staleBanner, _errorMessage;

    /// <summary>Creates the view model; nothing loads until <c>LoadAsync</c>.</summary>
    /// <param name="client">The forecast client.</param>
    /// <param name="store">The app's saved state.</param>
    /// <param name="strings">The text lookup.</param>
    /// <param name="display">The PC's culture and clock; the current one by default.</param>
    /// <param name="now">The current time, Unix seconds.</param>
    public NightsViewModel(OpenMeteoClient client, AppStore store, IStrings strings, DisplayContext? display = null,
        Func<double>? now = null)
    {
        _client = client;
        _store = store;
        _strings = strings;
        _display = display ?? DisplayContext.Current;
        _now = now ?? (() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0);
    }

    /// <summary>
    /// Whether a load also warms the other places' caches, in one combined request (the app turns it on).
    /// </summary>
    public bool PrefetchesOtherPlaces { get; set; }

    /// <summary>Warming the other places' caches, after the last load.</summary>
    public Task? Prefetch { get; private set; }

    /// <summary>What the screen shows.</summary>
    public NightsState State { get => _state; private set => SetProperty(ref _state, value); }
    /// <summary>The nights, tonight first.</summary>
    public IReadOnlyList<NightCardViewModel> Nights { get => _nights; private set => SetProperty(ref _nights, value); }
    /// <summary>The selected night's detail, or null.</summary>
    public NightDetailViewModel? Detail { get => _detail; private set => SetProperty(ref _detail, value); }
    /// <summary>The forecast is a saved copy served because fetching failed.</summary>
    public bool IsStale { get => _isStale; private set => SetProperty(ref _isStale, value); }
    /// <summary>Stale and older than <c>TonightSummary.StaleAfter</c> (6 h): the list is shown dimmed.</summary>
    public bool IsDimmed { get => _isDimmed; private set => SetProperty(ref _isDimmed, value); }
    /// <summary>"Offline — showing forecast from …" when stale, else null.</summary>
    public string? StaleBanner { get => _staleBanner; private set => SetProperty(ref _staleBanner, value); }
    /// <summary>Why the forecast is unavailable, or null.</summary>
    public string? ErrorMessage { get => _errorMessage; private set => SetProperty(ref _errorMessage, value); }
    /// <summary>A load is in flight (the Refresh button shows progress).</summary>
    public bool IsRefreshing { get => _isRefreshing; private set => SetProperty(ref _isRefreshing, value); }

    /// <summary>The selected place, or null.</summary>
    public Place? Place => _store.SelectedPlace;
    /// <summary>Every place: the current location, then the saved ones.</summary>
    public IReadOnlyList<Place> Places => _store.AllPlaces;

    /// <summary>
    /// The night shown in detail. Setting a night without dark hours, or null, shows the default night instead.
    /// </summary>
    public NightCardViewModel? SelectedNight
    {
        get => _selectedNight;
        set
        {
            var chosen = value is { HasHours: true } ? value : DefaultCard(null);
            if (SetProperty(ref _selectedNight, chosen)) Detail = chosen is null ? null : DetailFor(chosen);
        }
    }

    /// <summary>Shows another place and loads it.</summary>
    /// <param name="id">The place's id.</param>
    public Task SelectPlaceAsync(Guid id)
    {
        _store.SelectedPlaceId = id;
        OnPropertyChanged(nameof(Place));
        return LoadAsync();
    }

    /// <summary>
    /// Opens a night from a notification or link: shows its place, then selects that night once the forecast is in. An
    /// unknown place or a night no longer forecast shows the default.
    /// </summary>
    /// <param name="placeId">The place's id.</param>
    /// <param name="date">The night's evening date.</param>
    public Task OpenNightAsync(Guid placeId, NodaTime.LocalDate date)
    {
        if (_store.AllPlaces.All(p => p.Id != placeId)) return LoadAsync();
        _pendingNight = (placeId, date);
        if (_store.SelectedPlaceId != placeId) _store.SelectedPlaceId = placeId;
        OnPropertyChanged(nameof(Place));
        return LoadAsync();
    }

    /// <summary>
    /// Loads the selected place, cancelling a load still in flight. Reloading the place on screen keeps its nights
    /// visible while it runs; another place shows Loading rather than the wrong place's nights.
    /// </summary>
    /// <param name="forceRefresh">True for a manual refresh (refetches unless the cache is under 10 minutes old).</param>
    public async Task LoadAsync(bool forceRefresh = false)
    {
        _load?.Cancel();
        var load = new CancellationTokenSource();
        _load = load;
        OnPropertyChanged(nameof(Place));
        OnPropertyChanged(nameof(Places));

        if (_store.SelectedPlace is not { } place)
        {
            Clear(NightsState.NoPlace, null);
            return;
        }
        var model = _store.Settings.WeatherModel;
        var showing = _source?.Place.Id == place.Id && State is NightsState.Forecast or NightsState.NoDarkHours;
        if (!showing) Clear(NightsState.Loading, null);
        IsRefreshing = true;
        try
        {
            ForecastResult result;
            try
            {
                result = await _client.ForecastAsync(place.Coordinate, model, forceRefresh, load.Token);
            }
            catch (OpenMeteoException error) when (!load.IsCancellationRequested)
            {
                Clear(NightsState.Unavailable, Message(error));
                return;
            }
            catch (Exception error) when (!load.IsCancellationRequested && error is not OperationCanceledException)
            {
                Clear(NightsState.Unavailable, Message(new OpenMeteoException(OpenMeteoFailure.OfflineNoCache)));
                return;
            }
            if (load.IsCancellationRequested) return;

            var keepSelection = _source?.Place.Id == place.Id ? _selectedNight?.Id : null;
            _source = (result.Bundle, place);
            ShownModel = model;
            IsStale = result.ServedFromCacheAfterError;
            Present(keepSelection);
            if (!IsStale) PrefetchOtherPlaces(place, model);
        }
        catch (OperationCanceledException) when (load.IsCancellationRequested)
        {
            // A newer load replaced this one.
        }
        finally
        {
            if (_load == load) IsRefreshing = false;
        }
    }

    /// <summary>Fetches the other places' forecasts in the background, so switching to one needs no network.</summary>
    /// <param name="place">The place just loaded.</param>
    /// <param name="model">The weather model.</param>
    private void PrefetchOtherPlaces(Place place, WeatherModel model)
    {
        if (!PrefetchesOtherPlaces) return;
        var others = _store.AllPlaces.Where(p => p.Id != place.Id).Select(p => p.Coordinate).ToList();
        if (others.Count == 0) return;
        var client = _client;
        Prefetch = Task.Run(() => client.PrefetchAsync(others, model, CancellationToken.None));
    }

    /// <summary>
    /// Rebuilds the nights on screen from the forecast already loaded, after a settings change (units, time display,
    /// ignoring the Moon), without a fetch.
    /// </summary>
    public void Rebuild()
    {
        if (_source is null || State is not (NightsState.Forecast or NightsState.NoDarkHours)) return;
        Present(_selectedNight?.Id);
    }

    /// <summary>
    /// Rebuilds the nights on screen when the first one's title is out of date: at midnight "Tonight" becomes "This
    /// Morning", and at noon the next night takes over. The window calls it often; it does nothing the rest of the time.
    /// </summary>
    public void UpdateForTime()
    {
        if (Nights.FirstOrDefault() is { } first && first.IsMorning != first.Night.Window.IsMorning(_now())) Rebuild();
    }

    /// <summary>Builds the nights and detail from the loaded forecast, keeping a selection where it can.</summary>
    /// <param name="selectedId">The night to keep selected, or null for the default.</param>
    private void Present(double? selectedId)
    {
        var (bundle, loaded) = _source!.Value;
        // The place as it is now: its Bortle class may have changed since the load.
        var place = _store.AllPlaces.FirstOrDefault(p => p.Id == loaded.Id) ?? loaded;
        var now = _now();
        var nights = ForecastBuilder.Build(bundle, place.Coordinate, now,
            options: new ScoringOptions(_store.Settings.IgnoreMoonForDeepSky, place.Bortle, _store.Settings.NightRating));
        var presenter = Presenter(now);
        Nights = nights.Select((night, i) => new NightCardViewModel(night, i == 0, presenter)).ToList();
        IsDimmed = IsStale && now - bundle.FetchedAt > TonightSummary.StaleAfter;
        StaleBanner = IsStale
            ? Text().T("Offline — showing forecast from %@",
                Formats(Text()).DateTime(bundle.FetchedAt, ViewModels.Formats.DisplayZone(bundle.Weather.TimeZone, _store.Settings.TimeDisplay)))
            : null;
        ErrorMessage = null;
        if (_pendingNight is { } pending && pending.PlaceId == place.Id)
        {
            _pendingNight = null;
            selectedId = Nights.FirstOrDefault(n => n.HasHours && n.Night.Window.EveningDate == pending.Date)?.Id ?? selectedId;
        }
        var selected = DefaultCard(selectedId);
        _selectedNight = selected;
        OnPropertyChanged(nameof(SelectedNight));
        Detail = selected is null ? null : DetailFor(selected);
        State = selected is null ? NightsState.NoDarkHours : NightsState.Forecast;
    }

    /// <summary>The listed night with this id if it has dark hours, else the default (<c>NightForecast.DefaultNight</c>).</summary>
    /// <param name="id">The night's id, or null.</param>
    /// <returns>The night's card, or null when no night has dark hours.</returns>
    private NightCardViewModel? DefaultCard(double? id)
    {
        var night = NightForecast.DefaultNight(id, Nights.Select(n => n.Night).ToList());
        return night is null ? null : Nights.First(n => n.Id == night.Id);
    }

    /// <summary>The detail view model for a night.</summary>
    /// <param name="card">The night.</param>
    /// <returns>The detail.</returns>
    private NightDetailViewModel DetailFor(NightCardViewModel card) =>
        new(card.Night, card.IsTonight, Presenter(_now()), _source is { } source
            ? _store.AllPlaces.FirstOrDefault(p => p.Id == source.Place.Id) ?? source.Place : null);

    /// <summary>Shows a state without nights.</summary>
    /// <param name="state">The state to show.</param>
    /// <param name="error">The error message, or null.</param>
    private void Clear(NightsState state, string? error)
    {
        _source = null;
        Nights = [];
        _selectedNight = null;
        OnPropertyChanged(nameof(SelectedNight));
        Detail = null;
        IsStale = false;
        IsDimmed = false;
        StaleBanner = null;
        ErrorMessage = error;
        State = state;
    }

    /// <summary>The message for a forecast failure.</summary>
    /// <param name="error">The error message, or null.</param>
    /// <returns>The message.</returns>
    private string Message(OpenMeteoException error) => error.Failure switch
    {
        OpenMeteoFailure.Http => Text().T("The forecast service returned an error (%lld). Try again later.", error.StatusCode ?? 0),
        OpenMeteoFailure.Decoding => _strings["The forecast data couldn’t be read. Try again later."],
        _ => _strings["You’re offline and there’s no saved forecast for this place yet."],
    };

    /// <summary>The text lookup in the PC's culture.</summary>
    /// <returns>The lookup.</returns>
    private Text Text() => new(_strings, _display.Culture);
    /// <summary>Formatters on the app's clock.</summary>
    /// <param name="text">The text lookup.</param>
    /// <returns>The formatters.</returns>
    private Formats Formats(Text text) => new(text, _display, _store.Settings.Clock);

    /// <summary>A presenter with the current settings.</summary>
    /// <param name="now">The current time, Unix seconds.</param>
    /// <returns>The presenter.</returns>
    private NightPresenter Presenter(double now)
    {
        var text = Text();
        var formats = Formats(text);
        return new NightPresenter(text, formats, new ScoreText(text, formats), _store.Settings, now);
    }
}
