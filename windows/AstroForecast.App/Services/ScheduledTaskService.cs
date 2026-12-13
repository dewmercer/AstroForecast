// windows/AstroForecast.App/Services/ScheduledTaskService.cs
//
// Purpose:
//   Creates and deletes the evening check's Task Scheduler task with schtasks.exe.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Diagnostics;
using System.Text;
using AstroForecast.ViewModels;

namespace AstroForecast.App.Services;

/// <summary>
/// Creates and deletes the per-user "Astro Forecast Evening Check" task with schtasks.exe (no admin rights needed).
/// </summary>
internal sealed class ScheduledTaskService : IScheduledTaskService
{
    /// <summary>Creates or replaces the daily task at this local time from <c>EveningTaskXml</c>, and deletes the legacy one.</summary>
    /// <param name="hour">The alert's hour, 0–23.</param>
    /// <param name="minute">The alert's minute, 0–59.</param>
    /// <returns>True when schtasks.exe created the task.</returns>
    public bool Schedule(int hour, int minute)
    {
        var executable = Environment.ProcessPath ?? Path.Combine(AppContext.BaseDirectory, "AstroForecast.exe");
        var user = Environment.UserDomainName + "\\" + Environment.UserName;
        var today = NodaTime.LocalDate.FromDateTime(DateTime.Today);
        var xml = Path.Combine(Path.GetTempPath(), "AstroForecast-task-" + Guid.NewGuid().ToString("N") + ".xml");
        try
        {
            File.WriteAllText(xml, EveningTaskXml.Build(hour, minute, executable, user, today), Encoding.Unicode);
            var created = Run("/Create", "/F", "/TN", EveningTaskXml.TaskName, "/XML", xml) == 0;
            RemoveLegacy();
            return created;
        }
        catch (IOException)
        {
            return false;
        }
        finally
        {
            try { File.Delete(xml); } catch (IOException) { }
        }
    }

    /// <summary>Deletes the task, and the legacy one.</summary>
    /// <returns>True when there is no task left.</returns>
    public bool Remove()
    {
        var removed = Run("/Query", "/TN", EveningTaskXml.TaskName) != 0
            || Run("/Delete", "/F", "/TN", EveningTaskXml.TaskName) == 0;
        RemoveLegacy();
        return removed;
    }

    /// <summary>The task under the app's old name, from a version before the rename.</summary>
    private static void RemoveLegacy()
    {
        if (Run("/Query", "/TN", EveningTaskXml.LegacyTaskName) == 0) Run("/Delete", "/F", "/TN", EveningTaskXml.LegacyTaskName);
    }

    /// <summary>Runs schtasks.exe without a window, waiting at most 15 seconds.</summary>
    /// <param name="arguments">Its arguments.</param>
    /// <returns>Its exit code, or -1 when it couldn't start or timed out.</returns>
    private static int Run(params string[] arguments)
    {
        var start = new ProcessStartInfo("schtasks.exe")
        {
            CreateNoWindow = true,
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
        };
        foreach (var argument in arguments) start.ArgumentList.Add(argument);
        try
        {
            using var process = Process.Start(start);
            if (process is null) return -1;
            // Drain both pipes in the background: reading them to the end first would wait for the process to exit,
            // so a hung schtasks.exe would never time out.
            var output = process.StandardOutput.ReadToEndAsync();
            var error = process.StandardError.ReadToEndAsync();
            if (!process.WaitForExit(15000))
            {
                try { process.Kill(); } catch (InvalidOperationException) { }
                return -1;
            }
            Task.WaitAll(output, error);
            return process.ExitCode;
        }
        catch (System.ComponentModel.Win32Exception)
        {
            return -1;
        }
    }
}
