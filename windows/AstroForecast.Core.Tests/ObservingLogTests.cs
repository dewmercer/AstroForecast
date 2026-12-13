// windows/AstroForecast.Core.Tests/ObservingLogTests.cs
//
// Purpose:
//   Tests for the observing log's encoding, merging and sorting.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Log;
using AstroForecast.Core.Models;
using Xunit;

namespace AstroForecast.Core.Tests;

// Mirrors AstroForecastKitTests/ObservingLogTests.swift.

/// <summary>Tests for Observing log.</summary>
public class ObservingLogTests
{
    /// <summary>A log entry at Home.</summary>
    /// <param name="id">Its id; a new one by default.</param>
    /// <param name="day">Its date, in days since 1970.</param>
    /// <param name="modified">When it was last edited, Unix seconds.</param>
    /// <param name="notes">Its notes.</param>
    /// <returns>The entry.</returns>
    private static LogEntry Entry(Guid? id = null, int day = 1, double modified = 100, string notes = "") =>
        new(id ?? Guid.NewGuid(), day * 86_400, "Home", modified, Notes: notes);

    /// <summary>Test: Merge keeps the later edit of each entry.</summary>
    [Fact]
    public void MergeKeepsTheLaterEditOfEachEntry()
    {
        var shared = Guid.NewGuid();
        LogEntry[] local = [Entry(shared, 2, 100, "old"), Entry(day: 1, modified: 50)];
        LogEntry[] remote = [Entry(shared, 2, 200, "new"), Entry(day: 3, modified: 10)];
        var merged = ObservingLog.Merged(local, remote);
        Assert.Equal(3, merged.Count);
        Assert.Equal("new", merged.First(e => e.Id == shared).Notes);
        Assert.Equal(merged.Select(e => e.Date).OrderDescending(), merged.Select(e => e.Date));
        Assert.Equal(merged, ObservingLog.Merged(remote, local));
    }

    /// <summary>The Apple apps' JSON reads, sparse fields included, and round-trips.</summary>
    [Fact]
    public void ReadsTheKitsJson()
    {
        var entries = ObservingLog.Decode(
            """[{"id":"11111111-2222-3333-4444-555555555555","date":1800000000,"placeName":"Home","modified":1800000000,"seeing":5}]""")!;
        var entry = Assert.Single(entries);
        Assert.Equal("Home", entry.PlaceName);
        Assert.Equal(Rating.Excellent, entry.Seeing);
        Assert.Equal("", entry.Notes);
        Assert.Equal(entries, ObservingLog.Decode(ObservingLog.Encode(entries)));
        Assert.Null(ObservingLog.Decode("not json"));
    }
}
