using AstroForecast.ViewModels;
using Windows.Devices.Geolocation;

namespace AstroForecast.App.Services;

/// The PC's location from Windows, at city precision and rounded to 2 decimals before it leaves this class.
internal sealed class WindowsLocationService : ILocationService
{
    public async Task<LocationFix> LocateAsync(CancellationToken cancellationToken)
    {
        try
        {
            var access = await Geolocator.RequestAccessAsync().AsTask(cancellationToken);
            if (access != GeolocationAccessStatus.Allowed) return new LocationFix(LocationStatus.Denied);
            var locator = new Geolocator { DesiredAccuracy = PositionAccuracy.Default, DesiredAccuracyInMeters = 3000 };
            var position = await locator.GetGeopositionAsync(TimeSpan.FromMinutes(30), TimeSpan.FromSeconds(15)).AsTask(cancellationToken);
            var point = position.Coordinate.Point.Position;
            return LocationRounding.Round(point.Latitude, point.Longitude) is { } rounded
                ? new LocationFix(LocationStatus.Found, rounded.Latitude, rounded.Longitude)
                : new LocationFix(LocationStatus.Unavailable);
        }
        catch (UnauthorizedAccessException)
        {
            return new LocationFix(LocationStatus.Denied);
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            return new LocationFix(LocationStatus.Unavailable);
        }
    }
}
