// windows/AstroForecast.ViewModels/AutoBortle.cs
//
// Purpose:
//   Looks up places' Bortle classes on lightpollutionmap.info when the setting is on, applies them to the app
//   store, and raises one notice when a lookup fails. Port of Places/AutoBortle.swift.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.LightPollution;
using AstroForecast.Core.Models;
using CommunityToolkit.Mvvm.ComponentModel;

namespace AstroForecast.ViewModels;

/// <summary>
/// Automatic Bortle lookups. A failed lookup leaves the place as it was (a stale automatic class on a moved current
/// location is cleared) and raises <see cref="FailureNotice"/> once per run of failures; a missing key or a cancelled
/// lookup is silent.
/// </summary>
public sealed class AutoBortle : ObservableObject
{
    /// <summary>The app's saved state.</summary>
    private readonly AppStore _store;
    /// <summary>Looks up the Bortle class (1 to 9) at a coordinate.</summary>
    private readonly Func<Coordinate, CancellationToken, Task<int>> _lookup;
    /// <summary>The places being looked up now, so one place is never looked up twice at once.</summary>
    private readonly HashSet<Guid> _inFlight = [];
    /// <summary>True once a failure has raised the notice, until a lookup succeeds.</summary>
    private bool _noticeRaised;
    /// <summary>Backs <see cref="FailureNotice"/>.</summary>
    private bool _failureNotice;

    /// <summary>Creates the service.</summary>
    /// <param name="store">The app store holding the places and settings.</param>
    /// <param name="lookup">Looks up the Bortle class (1 to 9) at a coordinate.</param>
    public AutoBortle(AppStore store, Func<Coordinate, CancellationToken, Task<int>> lookup)
    {
        _store = store;
        _lookup = lookup;
    }

    /// <summary>True while the "couldn't be downloaded" notice should show; cleared by <see cref="DismissNotice"/>.</summary>
    public bool FailureNotice
    {
        get => _failureNotice;
        private set => SetProperty(ref _failureNotice, value);
    }

    /// <summary>Looks up one place when the policy says it needs it, and applies the result.</summary>
    /// <param name="placeId">The saved place's or the current location's id.</param>
    /// <param name="cancellationToken">Cancels the lookup (no notice is raised).</param>
    /// <returns>A task that completes when the lookup is applied or has failed.</returns>
    public async Task UpdateAsync(Guid placeId, CancellationToken cancellationToken = default)
    {
        if (_store.Place(placeId) is not { } place || !AutoBortlePolicy.NeedsLookup(place, _store.Settings.AutoBortle)) return;
        if (!_inFlight.Add(placeId)) return;
        var point = place.Coordinate;
        try
        {
            _store.ApplyAutomaticBortle(placeId, await _lookup(point, cancellationToken), point);
            _noticeRaised = false;
        }
        catch (LightPollutionException e) when (e.Failure == LightPollutionFailure.MissingKey)
        {
            // A build without a key skips lookups quietly: nothing to tell the user.
        }
        catch (OperationCanceledException)
        {
            // A cancelled lookup is not a failure.
        }
        catch (Exception)
        {
            // Any other failure (offline, HTTP error, a rejected key) leaves the place as it was and raises the notice.
            if (place.IsCurrentLocation && place.BortleIsAutomatic) _store.ApplyAutomaticBortle(placeId, null, point);
            if (!_noticeRaised)
            {
                _noticeRaised = true;
                FailureNotice = true;
            }
        }
        finally
        {
            _inFlight.Remove(placeId);
        }
    }

    /// <summary>Looks up the current location, then every saved place, as each needs it.</summary>
    /// <param name="cancellationToken">Cancels the lookups.</param>
    /// <returns>A task that completes when every lookup has finished.</returns>
    public async Task UpdateAllAsync(CancellationToken cancellationToken = default)
    {
        var ids = (_store.Current is { } current ? [current.Id] : Array.Empty<Guid>()).Concat(_store.Saved.Select(p => p.Id)).ToList();
        foreach (var id in ids) await UpdateAsync(id, cancellationToken).ConfigureAwait(true);
    }

    /// <summary>Hides the notice; it shows again only after a lookup has succeeded and a later one fails.</summary>
    public void DismissNotice() => FailureNotice = false;
}
