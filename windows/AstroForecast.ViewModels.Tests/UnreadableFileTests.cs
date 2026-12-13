// windows/AstroForecast.ViewModels.Tests/UnreadableFileTests.cs
//
// Purpose:
//   Tests that a data file which exists but can't be read at startup (locked, say) is never overwritten, so the
//   empty state shown for that session can't replace the user's places, settings or observing log.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Log;
using AstroForecast.Core.Models;
using AstroForecast.ViewModels;
using Xunit;

namespace AstroForecast.ViewModels.Tests;

/// <summary>Tests for data files that can't be read at startup.</summary>
public class UnreadableFileTests
{
    /// <summary>
    /// Makes a file unreadable until the returned handle is disposed: an exclusive lock on Windows, no permissions
    /// elsewhere.
    /// </summary>
    /// <param name="path">The file; it must exist.</param>
    /// <returns>Disposing it makes the file readable again.</returns>
    private static IDisposable MakeUnreadable(string path)
    {
        if (OperatingSystem.IsWindows()) return new FileStream(path, FileMode.Open, FileAccess.ReadWrite, FileShare.None);
        return RemovePermissions(path);
    }

    /// <summary>Takes away every permission on a file until the returned handle is disposed (not on Windows).</summary>
    /// <param name="path">The file; it must exist.</param>
    /// <returns>Disposing it restores the file's permissions.</returns>
    [System.Runtime.Versioning.UnsupportedOSPlatform("windows")]
    private static IDisposable RemovePermissions(string path)
    {
        var mode = File.GetUnixFileMode(path);
        File.SetUnixFileMode(path, UnixFileMode.None);
        return new Restore(() => File.SetUnixFileMode(path, mode));
    }

    /// <summary>Runs an action when disposed.</summary>
    /// <param name="action">What to run.</param>
    private sealed class Restore(Action action) : IDisposable
    {
        /// <inheritdoc/>
        public void Dispose() => action();
    }

    /// <summary>A new, empty folder for one test.</summary>
    /// <returns>The folder's path.</returns>
    private static string NewDirectory()
    {
        var directory = Path.Combine(Path.GetTempPath(), "AFUnreadable-" + Guid.NewGuid());
        Directory.CreateDirectory(directory);
        return directory;
    }

    /// <summary>Test: an unreadable observing log starts empty and isn't overwritten by a save or a delete.</summary>
    [Fact]
    public void LogStore_LeavesAnUnreadableLogAlone()
    {
        var directory = NewDirectory();
        var kept = new LogEntry(Guid.NewGuid(), 1_800_000_000, "London", 1_800_000_000);
        new LogStore(directory).Save(kept);
        var path = Path.Combine(directory, "observing-log.json");
        var before = File.ReadAllText(path);

        using (MakeUnreadable(path))
        {
            var store = new LogStore(directory);
            Assert.Empty(store.Entries);
            var changes = 0;
            store.Changed += (_, _) => changes++;
            store.Save(new LogEntry(Guid.NewGuid(), 1_800_100_000, "Paris", 1_800_100_000));
            Assert.Single(store.Entries);  // kept in memory for the session
            Assert.Equal(1, changes);
        }

        Assert.Equal(before, File.ReadAllText(path));
        Assert.Equal(kept.Id, Assert.Single(new LogStore(directory).Entries).Id);
    }

    /// <summary>Test: unreadable places aren't overwritten when a place is added.</summary>
    [Fact]
    public void AppStore_LeavesUnreadablePlacesAlone()
    {
        var directory = NewDirectory();
        new AppStore(directory).AddPlace(Harness.London);
        var path = Path.Combine(directory, "places.json");
        var before = File.ReadAllText(path);

        using (MakeUnreadable(path))
        {
            var store = new AppStore(directory);
            Assert.Empty(store.Saved);
            store.AddPlace(new Place(Guid.NewGuid(), "Paris", Coordinate.Create(48.86, 2.35)!.Value));
            Assert.Single(store.Saved);
        }

        Assert.Equal(before, File.ReadAllText(path));
        Assert.Equal("London", Assert.Single(new AppStore(directory).Saved).Name);
    }

    /// <summary>Test: a log that reads but doesn't decode still starts empty and is replaced by the next save.</summary>
    [Fact]
    public void LogStore_ReplacesALogThatDoesNotDecode()
    {
        var directory = NewDirectory();
        File.WriteAllText(Path.Combine(directory, "observing-log.json"), "not json");
        var store = new LogStore(directory);
        Assert.Empty(store.Entries);
        store.Save(new LogEntry(Guid.NewGuid(), 1_800_000_000, "London", 1_800_000_000));
        Assert.Single(new LogStore(directory).Entries);
    }
}
