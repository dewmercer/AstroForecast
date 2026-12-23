// windows/AstroForecast.ViewModels/Places.cs
//
// Purpose:
//   The places and add-place view models, and the location service they use.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Input;
using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;
using CommunityToolkit.Mvvm.ComponentModel;

namespace AstroForecast.ViewModels;

/// <summary>The outcome of reading the PC's location.</summary>
public enum LocationStatus
{
    /// <summary>A position was found.</summary>
    Found,
    /// <summary>Location access is denied.</summary>
    Denied,
    /// <summary>No position: location is off or gave no fix.</summary>
    Unavailable,
}

/// <summary>
/// One location reading. Latitude and longitude are meaningful only when <c>Status</c> is <c>Found</c>.
/// </summary>
/// <param name="Status">Whether a fix was found.</param>
/// <param name="Latitude">The latitude, degrees; 0 without a fix.</param>
/// <param name="Longitude">The longitude, degrees; 0 without a fix.</param>
public sealed record LocationFix(LocationStatus Status, double Latitude = 0, double Longitude = 0);

/// <summary>The PC's location (Windows.Devices.Geolocation in the app).</summary>
public interface ILocationService
{
    /// <summary>Reads the PC's location once.</summary>
    /// <param name="cancellationToken">Cancels the request.</param>
    /// <returns>The fix, or why there is none.</returns>
    Task<LocationFix> LocateAsync(CancellationToken cancellationToken);
}

/// <summary>Rounds location fixes.</summary>
public static class LocationRounding
{
    /// <summary>A fix rounded to 2 decimal places (about 1 km), the only precision the app keeps or sends.</summary>
    /// <param name="latitude">The latitude, degrees.</param>
    /// <param name="longitude">The longitude, degrees.</param>
    /// <returns>The coordinate, or null when out of range.</returns>
    public static Coordinate? Round(double latitude, double longitude) =>
        Coordinate.Create(latitude, longitude)?.Rounded(2);
}

/// <summary>One place in the places list.</summary>
/// <param name="Id">The place's id.</param>
/// <param name="Name">Its name.</param>
/// <param name="Detail">Its coordinates, and its Bortle class when set.</param>
/// <param name="IsCurrentLocation">True for the PC's current location.</param>
/// <param name="CanMoveUp">Whether it can move up the list.</param>
/// <param name="CanMoveDown">Whether it can move down the list.</param>
/// <param name="Bortle">The place's Bortle class, or null.</param>
public sealed record PlaceRowViewModel(Guid Id, string Name, string Detail, bool IsCurrentLocation, bool CanMoveUp, bool CanMoveDown,
    int? Bortle = null)
{
    /// <summary>The current location can't be renamed, moved or removed.</summary>
    public bool CanEdit => !IsCurrentLocation;
}

/// <summary>
/// Manage places: the current location (when allowed) and saved places, renamed, reordered and deleted.
/// </summary>
public sealed class PlacesViewModel : ObservableObject
{
    /// <summary>The app's saved state.</summary>
    private readonly AppStore _store;
    /// <summary>The PC's location service.</summary>
    private readonly ILocationService _location;
    /// <summary>The text lookup.</summary>
    private readonly IStrings _strings;
    /// <summary>The PC's culture and clock.</summary>
    private readonly DisplayContext _display;
    /// <summary>Backs <c>Rows</c>.</summary>
    private IReadOnlyList<PlaceRowViewModel> _rows = [];
    /// <summary>Backs <c>LocationMessage</c>.</summary>
    private string? _locationMessage;
    /// <summary>Backs <c>IsSettlingLocation</c>.</summary>
    private bool _isSettlingLocation = true;
    /// <summary>Whether the last reading found location access refused.</summary>
    private bool _isLocationRefused;
    /// <summary>
    /// Rome, the place added without location access or places: GeoNames' coordinates, rounded to about 1 km.
    /// </summary>
    private static readonly Coordinate DefaultCoordinate = Coordinate.Create(41.89, 12.51)!.Value;

    /// <summary>Creates the view model and lists the places.</summary>
    /// <param name="store">The app's saved state.</param>
    /// <param name="location">The PC's location service.</param>
    /// <param name="strings">The text lookup.</param>
    /// <param name="display">The PC's culture and clock; the current one by default.</param>
    public PlacesViewModel(AppStore store, ILocationService location, IStrings strings, DisplayContext? display = null)
    {
        _store = store;
        _location = location;
        _strings = strings;
        _display = display ?? DisplayContext.Current;
        _store.Changed += (_, _) => UpdateRows();
        UpdateRows();
    }

    /// <summary>The current location, then the saved places.</summary>
    public IReadOnlyList<PlaceRowViewModel> Rows { get => _rows; private set => SetProperty(ref _rows, value); }

    /// <summary>Why there is no current location, when location access is off.</summary>
    public string? LocationMessage { get => _locationMessage; private set => SetProperty(ref _locationMessage, value); }

    /// <summary>
    /// True from launch until the first location reading ends. Having no place is only temporary then, so the window
    /// shows progress rather than "Add a place".
    /// </summary>
    public bool IsSettlingLocation { get => _isSettlingLocation; private set => SetProperty(ref _isSettlingLocation, value); }

    /// <summary>
    /// Whether to explain that places have to be added by hand: location access is refused and there are no places.
    /// </summary>
    public bool NeedsLocationNotice => _isLocationRefused && _store.AllPlaces.Count == 0;

    /// <summary>The explanation's Continue button: when there are no places, adds Rome, named in the app's language.</summary>
    public void ContinueWithoutLocation()
    {
        if (_store.AllPlaces.Count == 0) _store.AddPlace(new Place(Guid.NewGuid(), _strings["Rome, Italy"], DefaultCoordinate));
    }

    /// <summary>
    /// Reads the location: a fix replaces the current location, rounded; denied access removes it; a failed reading
    /// keeps the last one.
    /// </summary>
    /// <param name="cancellationToken">Cancels the request.</param>
    public async Task RefreshLocationAsync(CancellationToken cancellationToken = default)
    {
        LocationFix fix;
        try
        {
            fix = await _location.LocateAsync(cancellationToken);
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            fix = new LocationFix(LocationStatus.Unavailable);
        }
        _isLocationRefused = fix.Status == LocationStatus.Denied;
        switch (fix.Status)
        {
            case LocationStatus.Found when LocationRounding.Round(fix.Latitude, fix.Longitude) is { } coordinate:
                _store.UpdateCurrentLocation(coordinate, _strings["Current location"]);
                LocationMessage = null;
                break;
            case LocationStatus.Denied:
                if (_store.Current is not null) _store.ClearCurrentLocation();
                LocationMessage = _strings["Location access is off. You can turn it on in Settings."];
                break;
            default:
                LocationMessage = null;
                break;
        }
        IsSettlingLocation = false;
    }

    /// <summary>Renames a saved place.</summary>
    /// <param name="id">The place's id.</param>
    /// <param name="name">The new name.</param>
    public void Rename(Guid id, string name)
    {
        var trimmed = name.Trim();
        if (trimmed.Length > 0) _store.RenamePlace(id, trimmed);
    }

    /// <summary>Not set, then the Bortle classes 1–9, each named ("5 · Suburban sky").</summary>
    public IReadOnlyList<Option<int>> BortleOptions =>
        [new(_strings["Not set"], null), .. Enumerable.Range(1, 9).Select(b => new Option<int>(_strings[BortleKey(b)], b))];

    /// <summary>Sets a saved place's light pollution; it caps the place's deep-sky score.</summary>
    /// <param name="id">The place's id.</param>
    /// <param name="bortle">The class, clamped to 1–9, or null.</param>
    public void SetBortle(Guid id, int? bortle) => _store.SetBortle(id, bortle);

    /// <summary>The Apple app's catalog keys for the classes.</summary>
    /// <param name="bortle">The place's Bortle class, or null.</param>
    /// <returns>The catalog key, e.g. "1 · Excellent dark site".</returns>
    public static string BortleKey(int bortle) => bortle switch
    {
        1 => "1 · Excellent dark site",
        2 => "2 · Typical dark site",
        3 => "3 · Rural sky",
        4 => "4 · Rural/suburban transition",
        5 => "5 · Suburban sky",
        6 => "6 · Bright suburban sky",
        7 => "7 · Suburban/urban transition",
        8 => "8 · City sky",
        _ => "9 · Inner-city sky",
    };

    /// <summary>Moves a saved place up one.</summary>
    /// <param name="id">The place's id.</param>
    public void MoveUp(Guid id) => Move(id, -1);
    /// <summary>Moves a saved place down one.</summary>
    /// <param name="id">The place's id.</param>
    public void MoveDown(Guid id) => Move(id, +1);

    /// <summary>
    /// Deleting the place on screen shows the default place (as <c>WidgetPlace.Resolve</c>'s "same as app").
    /// </summary>
    /// <param name="id">The place's id.</param>
    public void Delete(Guid id)
    {
        if (_store.SelectedPlaceId == id) _store.SelectedPlaceId = null;
        _store.DeletePlace(id);
    }

    /// <summary>Moves a saved place by one.</summary>
    /// <param name="id">The place's id.</param>
    /// <param name="by">-1 to move up, +1 to move down.</param>
    private void Move(Guid id, int by)
    {
        var index = _store.Saved.ToList().FindIndex(p => p.Id == id);
        if (index >= 0) _store.MovePlace(index, index + by);
    }

    /// <summary>A place's detail line with its Bortle class when it has one, marked "(automatic)" when found automatically.</summary>
    /// <param name="coordinates">The place's formatted coordinates.</param>
    /// <param name="place">The place.</param>
    /// <param name="text">The text lookup.</param>
    /// <returns>The detail line.</returns>
    private static string WithBortle(string coordinates, Place place, Text text) => place.Bortle is not { } bortle
        ? coordinates
        : coordinates + " · " + text.T(place.BortleIsAutomatic ? "Bortle %lld (automatic)" : "Bortle %lld", bortle);

    /// <summary>Rebuilds the rows from the store.</summary>
    private void UpdateRows()
    {
        var formats = new Formats(new Text(_strings, _display.Culture), _display);
        var format = _store.Settings.CoordinateFormat;
        var saved = _store.Saved;
        var rows = new List<PlaceRowViewModel>();
        var text = new Text(_strings, _display.Culture);
        if (_store.Current is { } current)
            rows.Add(new(current.Id, current.Name, WithBortle(formats.Coordinate(current.Coordinate, format), current, text), true, false, false));
        for (var i = 0; i < saved.Count; i++)
        {
            var detail = WithBortle(formats.Coordinate(saved[i].Coordinate, format), saved[i], text);
            rows.Add(new(saved[i].Id, saved[i].Name, detail, false, i > 0, i < saved.Count - 1, saved[i].Bortle));
        }
        Rows = rows;
    }
}

/// <summary>Add a place by name search (Open-Meteo geocoding, debounced) or typed coordinates.</summary>
public sealed class AddPlaceViewModel : ObservableObject
{
    /// <summary>The shortest text searched, in characters.</summary>
    private const int MinimumQueryLength = 2;
    /// <summary>Searches by name.</summary>
    private readonly OpenMeteoClient _client;
    /// <summary>The text lookup.</summary>
    private readonly IStrings _strings;
    /// <summary>The PC's culture.</summary>
    private readonly DisplayContext _display;
    /// <summary>The app's saved state, for the coordinate format.</summary>
    private readonly AppStore _store;
    /// <summary>The typing pause before a search.</summary>
    private readonly TimeSpan _debounce;
    /// <summary>Cancels the search in flight.</summary>
    private CancellationTokenSource? _search;
    /// <summary>The text typed.</summary>
    private string _query = "";
    /// <summary>The search results.</summary>
    private IReadOnlyList<GeocodingResult> _results = [];
    /// <summary>Backs <c>ParsedCoordinate</c>.</summary>
    private Coordinate? _parsed;
    /// <summary>Back <c>CoordinatesOutOfRange</c>, <c>IsSearching</c> and <c>SearchFailed</c>.</summary>
    private bool _outOfRange, _isSearching, _searchFailed;

    /// <summary>Creates the view model.</summary>
    /// <param name="client">The search client.</param>
    /// <param name="strings">The text lookup.</param>
    /// <param name="display">The PC's culture and clock; the current one by default.</param>
    /// <param name="store">The app's saved state.</param>
    /// <param name="debounce">The typing pause; 300 ms by default.</param>
    public AddPlaceViewModel(OpenMeteoClient client, IStrings strings, DisplayContext? display, AppStore store, TimeSpan? debounce = null)
    {
        _client = client;
        _strings = strings;
        _display = display ?? DisplayContext.Current;
        _store = store;
        _debounce = debounce ?? TimeSpan.FromMilliseconds(300);
    }

    /// <summary>The text typed.</summary>
    public string Query { get => _query; set => SetProperty(ref _query, value ?? ""); }
    /// <summary>The search results.</summary>
    public IReadOnlyList<GeocodingResult> Results { get => _results; private set => SetProperty(ref _results, value); }
    /// <summary>The query read as coordinates, when it is one.</summary>
    public Coordinate? ParsedCoordinate { get => _parsed; private set => SetProperty(ref _parsed, value); }
    /// <summary>The query looks like coordinates but isn't a valid pair.</summary>
    public bool CoordinatesOutOfRange { get => _outOfRange; private set => SetProperty(ref _outOfRange, value); }
    /// <summary>True while a search is running.</summary>
    public bool IsSearching { get => _isSearching; private set => SetProperty(ref _isSearching, value); }
    /// <summary>True when the last search failed (offline or a bad response).</summary>
    public bool SearchFailed { get => _searchFailed; private set => SetProperty(ref _searchFailed, value); }

    /// <summary>
    /// Re-reads the query after a change: coordinates at once, otherwise a search after the debounce. A newer call
    /// cancels an older one.
    /// </summary>
    public async Task UpdateAsync()
    {
        _search?.Cancel();
        var search = new CancellationTokenSource();
        _search = search;
        var current = Query.Trim();
        SearchFailed = false;
        CoordinatesOutOfRange = false;
        ParsedCoordinate = CoordinateParser.Parse(current);
        if (ParsedCoordinate is not null || current.Length < MinimumQueryLength)
        {
            Results = [];
            IsSearching = false;
            CoordinatesOutOfRange = ParsedCoordinate is null && LooksLikeCoordinates(current);
            return;
        }
        IsSearching = true;
        try
        {
            if (_debounce > TimeSpan.Zero) await Task.Delay(_debounce, search.Token);
            var found = await _client.SearchAsync(current, _display.Culture.TwoLetterISOLanguageName, search.Token);
            if (search.IsCancellationRequested) return;
            Results = found;
            CoordinatesOutOfRange = found.Count == 0 && LooksLikeCoordinates(current);
        }
        catch (OperationCanceledException) when (search.IsCancellationRequested)
        {
            return;
        }
        catch (Exception) when (!search.IsCancellationRequested)
        {
            Results = [];
            SearchFailed = true;
        }
        if (_search == search) IsSearching = false;
    }

    /// <summary>A place from a search result, named by its display name.</summary>
    /// <param name="result">The search result.</param>
    /// <returns>The place.</returns>
    public Place PlaceFrom(GeocodingResult result) => new(Guid.NewGuid(), result.DisplayName, result.Coordinate);

    /// <summary>A place at typed coordinates, named after them when the name is blank.</summary>
    /// <param name="coordinate">The typed coordinates.</param>
    /// <param name="name">Its name.</param>
    /// <returns>The place.</returns>
    public Place PlaceFrom(Coordinate coordinate, string name)
    {
        var trimmed = name.Trim();
        var formats = new Formats(new Text(_strings, _display.Culture), _display);
        return new Place(Guid.NewGuid(), trimmed.Length > 0 ? trimmed : formats.Coordinate(coordinate, _store.Settings.CoordinateFormat), coordinate);
    }

    /// <summary>Saves the place and shows it.</summary>
    /// <param name="place">The place picked.</param>
    public void Add(Place place)
    {
        _store.AddPlace(place);
        _store.SelectedPlaceId = place.Id;
    }

    /// <summary>Digits, signs, separators, degree marks and compass letters only, with at least two numbers.</summary>
    /// <param name="text">The text typed.</param>
    /// <returns>True when it looks like coordinates.</returns>
    private static bool LooksLikeCoordinates(string text)
    {
        const string allowed = "0123456789.,;:+-−°'\"′″NSEWnsew";
        if (!text.All(c => char.IsWhiteSpace(c) || allowed.Contains(c))) return false;
        return System.Text.RegularExpressions.Regex.Matches(text, @"\d+(?:[.,]\d+)?").Count >= 2;
    }
}
