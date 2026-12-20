// windows/AstroForecast.ViewModels.Tests/AutoBortleTests.cs
//
// Purpose:
//   Tests for automatic Bortle classes in the store and the lookup service: hand-set classes are never replaced,
//   a failed lookup shows one notice and leaves the place as it was, a missing key or a cancelled lookup is silent,
//   and a moving current location is looked up again after 10 km.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Globalization;
using AstroForecast.Core.LightPollution;
using AstroForecast.Core.Models;
using AstroForecast.ViewModels;
using NodaTime;

namespace AstroForecast.ViewModels.Tests;

// Ported from AutoBortleTests.swift and the PlaceStore/AppSettings tests.
/// <summary>Tests for automatic Bortle classes.</summary>
public class AutoBortleTests
{
    /// <summary>London, rounded as the store keeps it.</summary>
    private static readonly Coordinate London = Coordinate.Create(51.51, -0.13)!.Value;

    /// <summary>A store in a fresh folder with one saved place.</summary>
    /// <returns>The store and the saved place's id.</returns>
    private static (AppStore Store, Guid Id) StoreWithPlace()
    {
        var store = new AppStore(Directory.CreateTempSubdirectory("AFAuto").FullName);
        var place = new Place(Guid.NewGuid(), "London", London);
        store.AddPlace(place);
        return (store, place.Id);
    }

    /// <summary>A store in a fresh folder with a current location.</summary>
    /// <returns>The store and the current location's id.</returns>
    private static (AppStore Store, Guid Id) StoreWithCurrent()
    {
        var store = new AppStore(Directory.CreateTempSubdirectory("AFAuto").FullName);
        store.UpdateCurrentLocation(London, "Here");
        return (store, store.Current!.Id);
    }

    /// <summary>Test: The setting defaults to on.</summary>
    [Fact]
    public void SettingDefaultsToOn() => Assert.True(new AppSettings().AutoBortle);

    /// <summary>Test: Setting a class by hand marks it as hand-set.</summary>
    [Fact]
    public void SettingAClassByHandMarksItHandSet()
    {
        var (store, id) = StoreWithPlace();
        store.ApplyAutomaticBortle(id, 8, London);
        Assert.True(store.Saved[0].BortleIsAutomatic);
        store.SetBortle(id, 4);
        Assert.Equal(4, store.Saved[0].Bortle);
        Assert.False(store.Saved[0].BortleIsAutomatic);
        Assert.Null(store.Saved[0].BortlePulledAt);
    }

    /// <summary>Test: An automatic class never replaces a hand-set one.</summary>
    [Fact]
    public void AutomaticClassNeverReplacesHandSetOne()
    {
        var (store, id) = StoreWithPlace();
        store.SetBortle(id, 3);
        store.ApplyAutomaticBortle(id, 9, London);
        Assert.Equal(3, store.Saved[0].Bortle);
    }

    /// <summary>Test: A new fix keeps the current location's automatic class.</summary>
    [Fact]
    public void NewFixKeepsCurrentLocationsAutomaticClass()
    {
        var (store, id) = StoreWithCurrent();
        store.ApplyAutomaticBortle(id, 7, London);
        store.UpdateCurrentLocation(Coordinate.Create(51.52, -0.13)!.Value, "Here");
        Assert.Equal(7, store.Current!.Bortle);
        Assert.True(store.Current.BortleIsAutomatic);
        Assert.Equal(London, store.Current.BortlePulledAt);
    }

    /// <summary>Test: A new place gets an automatic class.</summary>
    [Fact]
    public async Task NewPlaceGetsAutomaticClass()
    {
        var (store, id) = StoreWithPlace();
        await new AutoBortle(store, (_, _) => Task.FromResult(6)).UpdateAsync(id);
        Assert.Equal(6, store.Saved[0].Bortle);
        Assert.True(store.Saved[0].BortleIsAutomatic);
        Assert.Equal(London, store.Saved[0].BortlePulledAt);
    }

    /// <summary>Test: With the setting off nothing happens.</summary>
    [Fact]
    public async Task SettingOffDoesNothing()
    {
        var (store, id) = StoreWithPlace();
        store.UpdateSettings(s => s with { AutoBortle = false });
        var calls = 0;
        await new AutoBortle(store, (_, _) => { calls++; return Task.FromResult(6); }).UpdateAsync(id);
        Assert.Equal(0, calls);
        Assert.Null(store.Saved[0].Bortle);
    }

    /// <summary>Test: A hand-set class is not replaced.</summary>
    [Fact]
    public async Task HandSetClassIsNotReplaced()
    {
        var (store, id) = StoreWithPlace();
        store.SetBortle(id, 2);
        var calls = 0;
        await new AutoBortle(store, (_, _) => { calls++; return Task.FromResult(9); }).UpdateAsync(id);
        Assert.Equal(0, calls);
        Assert.Equal(2, store.Saved[0].Bortle);
    }

    /// <summary>Test: A failed lookup leaves the place as it was and shows a notice.</summary>
    [Fact]
    public async Task FailureLeavesPlaceUncappedAndSetsNotice()
    {
        var (store, id) = StoreWithPlace();
        var auto = new AutoBortle(store, (_, _) => throw new HttpRequestException("offline"));
        await auto.UpdateAsync(id);
        Assert.Null(store.Saved[0].Bortle);
        Assert.True(auto.FailureNotice);
        auto.DismissNotice();
        Assert.False(auto.FailureNotice);
    }

    /// <summary>Test: A run of failures shows one notice.</summary>
    [Fact]
    public async Task FailureSetsNoticeOnceAcrossTwoRefreshes()
    {
        var (store, id) = StoreWithPlace();
        var auto = new AutoBortle(store, (_, _) => throw new HttpRequestException("offline"));
        await auto.UpdateAsync(id);
        auto.DismissNotice();
        await auto.UpdateAsync(id);
        Assert.False(auto.FailureNotice);
    }

    /// <summary>Test: A success re-arms the notice.</summary>
    [Fact]
    public async Task SuccessReArmsTheNotice()
    {
        var (store, id) = StoreWithPlace();
        var fail = true;
        var auto = new AutoBortle(store, (_, _) => fail ? throw new HttpRequestException("offline") : Task.FromResult(5));
        await auto.UpdateAsync(id);
        auto.DismissNotice();
        fail = false;
        await auto.UpdateAsync(id);
        var other = new Place(Guid.NewGuid(), "Paris", Coordinate.Create(48.86, 2.35)!.Value);
        store.AddPlace(other);
        fail = true;
        await auto.UpdateAsync(other.Id);
        Assert.True(auto.FailureNotice);
    }

    /// <summary>Test: A missing key is silent.</summary>
    [Fact]
    public async Task MissingKeyIsSilent()
    {
        var (store, id) = StoreWithPlace();
        var auto = new AutoBortle(store, (_, _) => throw new LightPollutionException(LightPollutionFailure.MissingKey));
        await auto.UpdateAsync(id);
        Assert.False(auto.FailureNotice);
        Assert.Null(store.Saved[0].Bortle);
    }

    /// <summary>Test: A cancelled lookup is silent.</summary>
    [Fact]
    public async Task CancelledLookupIsSilent()
    {
        var (store, id) = StoreWithPlace();
        var auto = new AutoBortle(store, (_, _) => throw new TaskCanceledException());
        await auto.UpdateAsync(id);
        Assert.False(auto.FailureNotice);
    }

    /// <summary>Test: A second update while one is in flight makes one request.</summary>
    [Fact]
    public async Task SecondUpdateWhileInFlightMakesOneRequest()
    {
        var (store, id) = StoreWithPlace();
        var gate = new TaskCompletionSource<int>();
        var calls = 0;
        var auto = new AutoBortle(store, (_, _) => { calls++; return gate.Task; });
        var first = auto.UpdateAsync(id);
        var second = auto.UpdateAsync(id);
        gate.SetResult(4);
        await Task.WhenAll(first, second);
        Assert.Equal(1, calls);
    }

    /// <summary>Test: The current location is looked up again at ten km.</summary>
    [Fact]
    public async Task CurrentLocationRelookedUpAtTenKm()
    {
        var (store, id) = StoreWithCurrent();
        var calls = 0;
        var auto = new AutoBortle(store, (_, _) => { calls++; return Task.FromResult(7); });
        await auto.UpdateAsync(id);
        store.UpdateCurrentLocation(Coordinate.Create(51.61, -0.13)!.Value, "Here");
        await auto.UpdateAsync(id);
        Assert.Equal(2, calls);
    }

    /// <summary>Test: The current location is not looked up again under ten km.</summary>
    [Fact]
    public async Task CurrentLocationNotRelookedUpUnderTenKm()
    {
        var (store, id) = StoreWithCurrent();
        var calls = 0;
        var auto = new AutoBortle(store, (_, _) => { calls++; return Task.FromResult(7); });
        await auto.UpdateAsync(id);
        store.UpdateCurrentLocation(Coordinate.Create(51.55, -0.13)!.Value, "Here");
        await auto.UpdateAsync(id);
        Assert.Equal(1, calls);
    }

    /// <summary>Test: A failed re-lookup of a moved current location clears its stale class.</summary>
    [Fact]
    public async Task FailedReLookupClearsStaleClass()
    {
        var (store, id) = StoreWithCurrent();
        var fail = false;
        var auto = new AutoBortle(store, (_, _) => fail ? throw new HttpRequestException("offline") : Task.FromResult(7));
        await auto.UpdateAsync(id);
        store.UpdateCurrentLocation(Coordinate.Create(51.7, -0.13)!.Value, "Here");
        fail = true;
        await auto.UpdateAsync(id);
        Assert.Null(store.Current!.Bortle);
    }

    /// <summary>Test: Update all looks up the current location and every saved place.</summary>
    [Fact]
    public async Task UpdateAllLooksUpEveryPlaceThatNeedsIt()
    {
        var (store, _) = StoreWithPlace();
        store.UpdateCurrentLocation(Coordinate.Create(40.71, -74.01)!.Value, "Here");
        await new AutoBortle(store, (_, _) => Task.FromResult(5)).UpdateAllAsync();
        Assert.Equal(5, store.Current!.Bortle);
        Assert.Equal(5, store.Saved[0].Bortle);
    }

    /// <summary>Test: The place row marks an automatic class.</summary>
    [Fact]
    public void PlaceRowMarksAnAutomaticClass()
    {
        var (store, id) = StoreWithPlace();
        var display = new DisplayContext(CultureInfo.GetCultureInfo("en-GB"), _ => Offset.Zero);
        var places = new PlacesViewModel(store, new FakeLocation(new LocationFix(LocationStatus.Unavailable)), new SourceStrings(), display);
        store.ApplyAutomaticBortle(id, 8, London);
        Assert.EndsWith("Bortle 8 (automatic)", places.Rows.Single().Detail);
        store.SetBortle(id, 8);
        Assert.EndsWith(" · Bortle 8", places.Rows.Single().Detail);
    }
}
