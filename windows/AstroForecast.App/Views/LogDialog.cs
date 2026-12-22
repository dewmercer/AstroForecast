// windows/AstroForecast.App/Views/LogDialog.cs
//
// Purpose:
//   The observing log dialog and the log entry editor.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Log;
using AstroForecast.Core.Models;
using AstroForecast.ViewModels;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace AstroForecast.App.Views;

/// <summary>
/// The observing log, newest first. "New entry" and a row's edit button close this dialog and ask the window to open
/// the editor (WinUI shows one dialog at a time).
/// </summary>
internal sealed class LogDialog : ContentDialog
{
    /// <summary>The log's rows and accuracy.</summary>
    private readonly LogViewModel _log;
    /// <summary>The text lookup.</summary>
    private readonly IStrings _s;
    /// <summary>The accuracy cards and entry rows.</summary>
    private readonly StackPanel _list = new();

    /// <summary>The entry to edit, or a new draft when <c>NewRequested</c>.</summary>
    public Guid? EditRequested { get; private set; }
    /// <summary>Whether "New entry" was chosen.</summary>
    public bool NewRequested { get; private set; }

    /// <summary>Builds the dialog; it follows the log's changes.</summary>
    /// <param name="log">The observing log's view model.</param>
    /// <param name="strings">The text lookup.</param>
    /// <param name="root">The window's XAML root the dialog opens over.</param>
    public LogDialog(LogViewModel log, IStrings strings, XamlRoot root)
    {
        _log = log;
        _s = strings;
        XamlRoot = root;
        Title = strings["Observing log"];
        PrimaryButtonText = strings["New entry"];
        CloseButtonText = strings["Done"];
        DefaultButton = ContentDialogButton.Close;
        PrimaryButtonClick += (_, _) => NewRequested = true;
        Content = new ScrollViewer { Content = _list, MinWidth = 440, MaxHeight = 480, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        System.ComponentModel.PropertyChangedEventHandler changed = (_, _) => Build();
        log.PropertyChanged += changed;
        Closed += (_, _) => log.PropertyChanged -= changed;
        Build();
    }

    /// <summary>Rebuilds the list: an empty message, or the accuracy cards and then the entries.</summary>
    private void Build()
    {
        _list.Children.Clear();
        var rows = _log.Rows;
        if (rows.Count == 0)
        {
            _list.Children.Add(new TextBlock { Text = _s["No observations yet"], FontWeight = FontWeights.SemiBold });
            _list.Children.Add(ScoreLineView.Secondary(_s["Log a night to compare what you saw with the forecast."], 14));
            return;
        }
        var accuracy = _log.Accuracy;
        if (accuracy.Count > 0)
        {
            _list.Children.Add(new TextBlock { Text = _log.AccuracyHeading, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 0, 0, 6) });
            foreach (var lines in accuracy)
            {
                var panel = new StackPanel { Spacing = 2, Padding = new Thickness(12, 8, 12, 8) };
                panel.Children.Add(new TextBlock { Text = lines[0], FontWeight = FontWeights.SemiBold });
                foreach (var line in lines.Skip(1)) panel.Children.Add(new TextBlock { Text = line, FontSize = 12, TextWrapping = TextWrapping.Wrap });
                _list.Children.Add(Cards.Frame(panel));
            }
            _list.Children.Add(new Border { Height = 8 });
        }
        foreach (var row in rows) _list.Children.Add(Row(row));
    }

    /// <summary>An entry's card, with edit and delete buttons.</summary>
    /// <param name="row">The entry's row.</param>
    /// <returns>The card.</returns>
    private FrameworkElement Row(LogRowViewModel row)
    {
        var grid = new Grid { ColumnSpacing = 8, Padding = new Thickness(12, 8, 8, 8) };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var text = new StackPanel { Spacing = 2 };
        text.Children.Add(new TextBlock { Text = row.Date, FontWeight = FontWeights.SemiBold });
        if (row.Place.Length > 0) text.Children.Add(ScoreLineView.Secondary(row.Place, 12));
        foreach (var line in new[] { row.Seen, row.Forecast, row.Targets })
            if (line is { } value) text.Children.Add(new TextBlock { Text = value, FontSize = 12, TextWrapping = TextWrapping.Wrap });
        grid.Children.Add(text);
        var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 2, VerticalAlignment = VerticalAlignment.Top };
        actions.Children.Add(Cards.IconButton("", _s["Edit"], (_, _) =>
        {
            EditRequested = row.Id;
            Hide();
        }));
        actions.Children.Add(Cards.IconButton("", _s["Delete"], (_, _) => _log.Delete(row.Id)));
        Grid.SetColumn(actions, 1);
        grid.Children.Add(actions);
        return Cards.Frame(grid);
    }
}

/// <summary>
/// Add or edit a log entry: when, where, the sky as seen, targets and notes. The forecast it was made with is kept.
/// </summary>
internal sealed class LogEntryDialog : ContentDialog
{
    /// <summary>Builds the editor; Save writes the entry to the log.</summary>
    /// <param name="log">The observing log's view model.</param>
    /// <param name="entry">The entry to edit, or a draft.</param>
    /// <param name="isNew">Whether it is a new entry (titles the dialog).</param>
    /// <param name="s">The text lookup.</param>
    /// <param name="root">The window's XAML root the dialog opens over.</param>
    public LogEntryDialog(LogViewModel log, LogEntry entry, bool isNew, IStrings s, XamlRoot root)
    {
        XamlRoot = root;
        Title = isNew ? s["New entry"] : s["Edit"];
        PrimaryButtonText = s["Save"];
        CloseButtonText = s["Cancel"];
        DefaultButton = ContentDialogButton.Primary;

        var local = DateTimeOffset.FromUnixTimeMilliseconds((long)(entry.Date * 1000)).ToLocalTime();
        var date = new DatePicker { Header = s["Date"], Date = local };
        var time = new TimePicker { SelectedTime = local.TimeOfDay, MinuteIncrement = 1 };
        var place = new TextBox { Header = s["Place"], Text = entry.PlaceName };
        /// <summary>A rating picker.</summary>
        /// <param name="header">Its label.</param>
        /// <param name="value">The rating selected, or null for none.</param>
        /// <returns>The picker.</returns>
        ComboBox RatingBox(string header, Rating? value)
        {
            var box = new ComboBox { Header = header, MinWidth = 200 };
            foreach (var option in log.RatingOptions) box.Items.Add(option.Label);
            box.SelectedIndex = Math.Max(0, log.RatingOptions.ToList().FindIndex(o => o.Value == value));
            return box;
        }
        var seeing = RatingBox(s["Seeing"], entry.Seeing);
        var transparency = RatingBox(s["Transparency"], entry.Transparency);
        var targets = new TextBox { Header = s["Targets"], Text = entry.Targets };
        var notes = new TextBox { Header = s["Notes"], Text = entry.Notes, AcceptsReturn = true, TextWrapping = TextWrapping.Wrap, MinHeight = 80 };

        var panel = new StackPanel { Spacing = 10, MinWidth = 400 };
        var when = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        when.Children.Add(date);
        time.VerticalAlignment = VerticalAlignment.Bottom;
        when.Children.Add(time);
        panel.Children.Add(when);
        panel.Children.Add(place);
        panel.Children.Add(new TextBlock { Text = s["How was the sky?"], FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 6, 0, 0) });
        panel.Children.Add(seeing);
        panel.Children.Add(transparency);
        panel.Children.Add(targets);
        panel.Children.Add(notes);
        Content = new ScrollViewer { Content = panel, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };

        PrimaryButtonClick += (_, _) =>
        {
            var day = date.Date.Date;
            var at = new DateTimeOffset(day + time.Time, TimeZoneInfo.Local.GetUtcOffset(day + time.Time));
            log.Save(entry with
            {
                Date = at.ToUnixTimeMilliseconds() / 1000.0,
                PlaceName = place.Text.Trim(),
                Seeing = log.RatingOptions[Math.Max(0, seeing.SelectedIndex)].Value,
                Transparency = log.RatingOptions[Math.Max(0, transparency.SelectedIndex)].Value,
                Targets = targets.Text.Trim(),
                Notes = notes.Text.Trim(),
            });
        };
    }
}
