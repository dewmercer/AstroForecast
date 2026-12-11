using System.Diagnostics;
using System.Text;
using AstroForecast.ViewModels;

namespace AstroForecast.App.Services;

/// Creates and deletes the per-user "Astro Forecast Evening Check" task with schtasks.exe (no admin rights needed).
internal sealed class ScheduledTaskService : IScheduledTaskService
{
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

    public bool Remove()
    {
        var removed = Run("/Query", "/TN", EveningTaskXml.TaskName) != 0
            || Run("/Delete", "/F", "/TN", EveningTaskXml.TaskName) == 0;
        RemoveLegacy();
        return removed;
    }

    /// The task under the app's old name, from a version before the rename.
    private static void RemoveLegacy()
    {
        if (Run("/Query", "/TN", EveningTaskXml.LegacyTaskName) == 0) Run("/Delete", "/F", "/TN", EveningTaskXml.LegacyTaskName);
    }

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
            process.StandardOutput.ReadToEnd();
            process.StandardError.ReadToEnd();
            return process.WaitForExit(15000) ? process.ExitCode : -1;
        }
        catch (System.ComponentModel.Win32Exception)
        {
            return -1;
        }
    }
}
