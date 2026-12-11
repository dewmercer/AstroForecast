using AstroForecast.Core.Input;
using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;
using CommunityToolkit.Mvvm.ComponentModel;

namespace AstroForecast.ViewModels;

public enum LocationStatus { Found, Denied, Unavailable }

/// One location reading. Latitude and longitude are meaningful only when `Status` is `Found`.
public sealed record LocationFix(LocationStatus Status, double Latitude = 0, double Longitude = 0);

/// The PC's location (Windows.Devices.Geolocation in the app).
public interface ILocationService
{
    Task<LocationFix> LocateAsync(CancellationToken cancellationToken);
}

public static class LocationRounding
{
    /// A fix rounded to 2 decimal places (about 1 km), the only precision the app keeps or sends.
    public static Coordinate? Round(double latitude, double longitude) =>
        Coordinate.Create(latitude, longitude)?.Rounded(2);
}

/// One place in the places list.
public sealed record PlaceRowViewModel(Guid Id, string Name, string Detail, bool IsCurrentLocation, bool CanMoveUp, bool CanMoveDown,
    int? Bortle = null)
{
    /// The current location can't be renamed, moved or removed.
    public bool CanEdit => !IsCurrentLocation;
}

/// Manage places: the current location (when allowed) and saved places, renamed, reordered and deleted.
public sealed class PlacesViewModel : ObservableObject
{
    private readonly AppStore _store;
    private readonly ILocationService _location;
    private readonly IStrings _strings;
    private readonly DisplayContext _display;
    private IReadOnlyList<PlaceRowViewModel> _rows = [];
    private string? _locationMessage;

    public PlacesViewModel(AppStore store, ILocationService location, IStrings strings, DisplayContext? display = null)
    {
        _store = store;
        _location = location;
        _strings = strings;
        _display = display ?? DisplayContext.Current;
        _store.Changed += (_, _) => UpdateRows();
        UpdateRows();
    }

    public IReadOnlyList<PlaceRowViewModel> Rows { get => _rows; private set => SetProperty(ref _rows, value); }

    /// Why there is no current location, when location access is off.
    public string? LocationMessage { get => _locationMessage; private set => SetProperty(ref _locationMessage, value); }

    /// Reads the location: a fix replaces the current location, rounded; denied access removes it; a failed reading
    /// keeps the last one.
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
    }

    public void Rename(Guid id, string name)
    {
        var trimmed = name.Trim();
        if (trimmed.Length > 0) _store.RenamePlace(id, trimmed);
    }

    /// Not set, then the Bortle classes 1–9, each named ("5 · Suburban sky").
    public IReadOnlyList<Option<int>> BortleOptions =>
        [new(_strings["Not set"], null), .. Enumerable.Range(1, 9).Select(b => new Option<int>(_strings[BortleKey(b)], b))];

    /// Sets a saved place's light pollution; it caps the place's deep-sky score.
    public void SetBortle(Guid id, int? bortle) => _store.SetBortle(id, bortle);

    /// The Apple app's catalog keys for the classes.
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

    public void MoveUp(Guid id) => Move(id, -1);
    public void MoveDown(Guid id) => Move(id, +1);

    /// Deleting the place on screen shows the default place (as `WidgetPlace.Resolve`'s "same as app").
    public void Delete(Guid id)
    {
        if (_store.SelectedPlaceId == id) _store.SelectedPlaceId = null;
        _store.DeletePlace(id);
    }

    private void Move(Guid id, int by)
    {
        var index = _store.Saved.ToList().FindIndex(p => p.Id == id);
        if (index >= 0) _store.MovePlace(index, index + by);
    }

    private void UpdateRows()
    {
        var formats = new Formats(new Text(_strings, _display.Culture), _display);
        var format = _store.Settings.CoordinateFormat;
        var saved = _store.Saved;
        var rows = new List<PlaceRowViewModel>();
        if (_store.Current is { } current)
            rows.Add(new(current.Id, current.Name, formats.Coordinate(current.Coordinate, format), true, false, false));
        var text = new Text(_strings, _display.Culture);
        for (var i = 0; i < saved.Count; i++)
        {
            var detail = formats.Coordinate(saved[i].Coordinate, format);
            if (saved[i].Bortle is { } bortle) detail += " · " + text.T("Bortle %lld", bortle);
            rows.Add(new(saved[i].Id, saved[i].Name, detail, false, i > 0, i < saved.Count - 1, saved[i].Bortle));
        }
        Rows = rows;
    }
}

/// Add a place by name search (Open-Meteo geocoding, debounced) or typed coordinates.
public sealed class AddPlaceViewModel : ObservableObject
{
    private const int MinimumQueryLength = 2;
    private readonly OpenMeteoClient _client;
    private readonly IStrings _strings;
    private readonly DisplayContext _display;
    private readonly AppStore _store;
    private readonly TimeSpan _debounce;
    private CancellationTokenSource? _search;
    private string _query = "";
    private IReadOnlyList<GeocodingResult> _results = [];
    private Coordinate? _parsed;
    private bool _outOfRange, _isSearching, _searchFailed;

    public AddPlaceViewModel(OpenMeteoClient client, IStrings strings, DisplayContext? display, AppStore store, TimeSpan? debounce = null)
    {
        _client = client;
        _strings = strings;
        _display = display ?? DisplayContext.Current;
        _store = store;
        _debounce = debounce ?? TimeSpan.FromMilliseconds(300);
    }

    public string Query { get => _query; set => SetProperty(ref _query, value ?? ""); }
    public IReadOnlyList<GeocodingResult> Results { get => _results; private set => SetProperty(ref _results, value); }
    /// The query read as coordinates, when it is one.
    public Coordinate? ParsedCoordinate { get => _parsed; private set => SetProperty(ref _parsed, value); }
    /// The query looks like coordinates but isn't a valid pair.
    public bool CoordinatesOutOfRange { get => _outOfRange; private set => SetProperty(ref _outOfRange, value); }
    public bool IsSearching { get => _isSearching; private set => SetProperty(ref _isSearching, value); }
    public bool SearchFailed { get => _searchFailed; private set => SetProperty(ref _searchFailed, value); }

    /// Re-reads the query after a change: coordinates at once, otherwise a search after the debounce. A newer call
    /// cancels an older one.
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

    public Place PlaceFrom(GeocodingResult result) => new(Guid.NewGuid(), result.DisplayName, result.Coordinate);

    /// A place at typed coordinates, named after them when the name is blank.
    public Place PlaceFrom(Coordinate coordinate, string name)
    {
        var trimmed = name.Trim();
        var formats = new Formats(new Text(_strings, _display.Culture), _display);
        return new Place(Guid.NewGuid(), trimmed.Length > 0 ? trimmed : formats.Coordinate(coordinate, _store.Settings.CoordinateFormat), coordinate);
    }

    /// Saves the place and shows it.
    public void Add(Place place)
    {
        _store.AddPlace(place);
        _store.SelectedPlaceId = place.Id;
    }

    /// Digits, signs, separators, degree marks and compass letters only, with at least two numbers.
    private static bool LooksLikeCoordinates(string text)
    {
        const string allowed = "0123456789.,;:+-−°'\"′″NSEWnsew";
        if (!text.All(c => char.IsWhiteSpace(c) || allowed.Contains(c))) return false;
        return System.Text.RegularExpressions.Regex.Matches(text, @"\d+(?:[.,]\d+)?").Count >= 2;
    }
}
