using AstroForecast.Core.Forecast;
using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.Core.Seeing;
using CommunityToolkit.Mvvm.ComponentModel;

namespace AstroForecast.ViewModels;

public enum NightsState
{
    Loading,
    /// Nights are listed and one with dark hours is shown in detail.
    Forecast,
    /// Nights are listed, but none has dark hours left (e.g. the midnight sun).
    NoDarkHours,
    /// The forecast failed and there is no saved copy; `ErrorMessage` says why.
    Unavailable,
    /// No current location and no saved place.
    NoPlace,
}

/// The main window's state: the selected place's nights, the selected night's detail, and freshness. A port of the
/// Mac `ForecastViewModel`.
public sealed class NightsViewModel : ObservableObject
{
    private readonly OpenMeteoClient _client;
    private readonly AppStore _store;
    private readonly IStrings _strings;
    private readonly DisplayContext _display;
    private readonly Func<double> _now;
    private CancellationTokenSource? _load;
    private (ForecastBundle Bundle, Place Place)? _source;

    /// The weather model the nights on screen came from.
    public WeatherModel ShownModel { get; private set; } = WeatherModel.BestMatch;

    /// Whether the chosen weather model differs from the one on screen, so a rebuild is not enough.
    public bool NeedsLoad => _source is not null && ShownModel != _store.Settings.WeatherModel;
    private (Guid PlaceId, NodaTime.LocalDate Date)? _pendingNight;

    private NightsState _state = NightsState.Loading;
    private IReadOnlyList<NightCardViewModel> _nights = [];
    private NightCardViewModel? _selectedNight;
    private NightDetailViewModel? _detail;
    private bool _isStale, _isDimmed, _isRefreshing;
    private string? _staleBanner, _errorMessage;

    public NightsViewModel(OpenMeteoClient client, AppStore store, IStrings strings, DisplayContext? display = null,
        Func<double>? now = null)
    {
        _client = client;
        _store = store;
        _strings = strings;
        _display = display ?? DisplayContext.Current;
        _now = now ?? (() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0);
    }

    /// Whether a load also warms the other places' caches, in one combined request (the app turns it on).
    public bool PrefetchesOtherPlaces { get; set; }

    /// Warming the other places' caches, after the last load.
    public Task? Prefetch { get; private set; }

    public NightsState State { get => _state; private set => SetProperty(ref _state, value); }
    public IReadOnlyList<NightCardViewModel> Nights { get => _nights; private set => SetProperty(ref _nights, value); }
    public NightDetailViewModel? Detail { get => _detail; private set => SetProperty(ref _detail, value); }
    /// The forecast is a saved copy served because fetching failed.
    public bool IsStale { get => _isStale; private set => SetProperty(ref _isStale, value); }
    /// Stale and older than `TonightSummary.StaleAfter` (6 h): the list is shown dimmed.
    public bool IsDimmed { get => _isDimmed; private set => SetProperty(ref _isDimmed, value); }
    public string? StaleBanner { get => _staleBanner; private set => SetProperty(ref _staleBanner, value); }
    public string? ErrorMessage { get => _errorMessage; private set => SetProperty(ref _errorMessage, value); }
    /// A load is in flight (the Refresh button shows progress).
    public bool IsRefreshing { get => _isRefreshing; private set => SetProperty(ref _isRefreshing, value); }

    public Place? Place => _store.SelectedPlace;
    public IReadOnlyList<Place> Places => _store.AllPlaces;

    /// The night shown in detail. Setting a night without dark hours, or null, shows the default night instead.
    public NightCardViewModel? SelectedNight
    {
        get => _selectedNight;
        set
        {
            var chosen = value is { HasHours: true } ? value : DefaultCard(null);
            if (SetProperty(ref _selectedNight, chosen)) Detail = chosen is null ? null : DetailFor(chosen);
        }
    }

    /// Shows another place and loads it.
    public Task SelectPlaceAsync(Guid id)
    {
        _store.SelectedPlaceId = id;
        OnPropertyChanged(nameof(Place));
        return LoadAsync();
    }

    /// Opens a night from a notification or link: shows its place, then selects that night once the forecast is
    /// in. An unknown place or a night no longer forecast shows the default.
    public Task OpenNightAsync(Guid placeId, NodaTime.LocalDate date)
    {
        if (_store.AllPlaces.All(p => p.Id != placeId)) return LoadAsync();
        _pendingNight = (placeId, date);
        if (_store.SelectedPlaceId != placeId) _store.SelectedPlaceId = placeId;
        OnPropertyChanged(nameof(Place));
        return LoadAsync();
    }

    /// Loads the selected place, cancelling a load still in flight. Reloading the place on screen keeps its nights
    /// visible while it runs; another place shows Loading rather than the wrong place's nights.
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

    /// Fetches the other places' forecasts in the background, so switching to one needs no network.
    private void PrefetchOtherPlaces(Place place, WeatherModel model)
    {
        if (!PrefetchesOtherPlaces) return;
        var others = _store.AllPlaces.Where(p => p.Id != place.Id).Select(p => p.Coordinate).ToList();
        if (others.Count == 0) return;
        var client = _client;
        Prefetch = Task.Run(() => client.PrefetchAsync(others, model, CancellationToken.None));
    }

    /// Rebuilds the nights on screen from the forecast already loaded, after a settings change (units, time display,
    /// ignoring the Moon), without a fetch.
    public void Rebuild()
    {
        if (_source is null || State is not (NightsState.Forecast or NightsState.NoDarkHours)) return;
        Present(_selectedNight?.Id);
    }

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

    private NightCardViewModel? DefaultCard(double? id)
    {
        var night = NightForecast.DefaultNight(id, Nights.Select(n => n.Night).ToList());
        return night is null ? null : Nights.First(n => n.Id == night.Id);
    }

    private NightDetailViewModel DetailFor(NightCardViewModel card) =>
        new(card.Night, card.IsTonight, Presenter(_now()), _source is { } source
            ? _store.AllPlaces.FirstOrDefault(p => p.Id == source.Place.Id) ?? source.Place : null);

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

    private string Message(OpenMeteoException error) => error.Failure switch
    {
        OpenMeteoFailure.Http => Text().T("The forecast service returned an error (%lld). Try again later.", error.StatusCode ?? 0),
        OpenMeteoFailure.Decoding => _strings["The forecast data couldn’t be read. Try again later."],
        _ => _strings["You’re offline and there’s no saved forecast for this place yet."],
    };

    private Text Text() => new(_strings, _display.Culture);
    private Formats Formats(Text text) => new(text, _display, _store.Settings.Clock);

    private NightPresenter Presenter(double now)
    {
        var text = Text();
        var formats = Formats(text);
        return new NightPresenter(text, formats, new ScoreText(text, formats), _store.Settings, now);
    }
}
