// windows/AstroForecast.App/Views/AddPlaceDialog.cs
//
// Purpose:
//   The add-place dialog: search by name or typed coordinates.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.ComponentModel;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace AstroForecast.App.Views;

/// <summary>
/// Add a place by searching for it or typing coordinates (Ctrl+N). Picking a result, or "Use coordinates", saves the
/// place, shows it and closes the dialog.
/// </summary>
internal sealed class AddPlaceDialog : ContentDialog
{
    /// <summary>The search and coordinate logic.</summary>
    private readonly AddPlaceViewModel _add;
    /// <summary>The text lookup.</summary>
    private readonly IStrings _s;
    /// <summary>The search box.</summary>
    private readonly TextBox _query;
    /// <summary>The area under the box: coordinates, a warning, results or progress.</summary>
    private readonly StackPanel _body = new() { Spacing = 8, MinHeight = 120 };
    /// <summary>A name for a place at typed coordinates.</summary>
    private readonly TextBox _coordinateName;

    /// <summary>Builds the dialog; each change to the query searches or parses it.</summary>
    /// <param name="add">The add-place view model.</param>
    /// <param name="strings">The text lookup.</param>
    /// <param name="root">The window's XAML root the dialog opens over.</param>
    public AddPlaceDialog(AddPlaceViewModel add, IStrings strings, XamlRoot root)
    {
        _add = add;
        _s = strings;
        XamlRoot = root;
        Title = strings["Add a place"];
        CloseButtonText = strings["Cancel"];

        _query = new TextBox { PlaceholderText = strings["City, place or coordinates"], MinWidth = 440 };
        _query.TextChanged += async (_, _) =>
        {
            _add.Query = _query.Text;
            try
            {
                await _add.UpdateAsync();
            }
            catch (Exception)
            {
                // The view model shows search failures.
            }
        };
        _coordinateName = new TextBox { PlaceholderText = strings["Name"] };

        var content = new StackPanel { Spacing = 8 };
        content.Children.Add(_query);
        content.Children.Add(ScoreLineView.Secondary(strings["Coordinates can be decimal (48.86, 2.35) or degrees, minutes, seconds."], 12));
        content.Children.Add(_body);
        Content = content;

        PropertyChangedEventHandler changed = (_, _) => Build();
        add.PropertyChanged += changed;
        Closed += (_, _) => add.PropertyChanged -= changed;
        Opened += (_, _) => _query.Focus(FocusState.Programmatic);
        Build();
    }

    /// <summary>Rebuilds the area under the box from the view model's state.</summary>
    private void Build()
    {
        _body.Children.Clear();
        if (_add.ParsedCoordinate is { } coordinate)
        {
            _body.Children.Add(_coordinateName);
            var use = new Button
            {
                Content = _s["Use coordinates"],
                Style = (Style)Application.Current.Resources["AccentButtonStyle"],
            };
            use.Click += (_, _) => Save(_add.PlaceFrom(coordinate, _coordinateName.Text));
            _body.Children.Add(use);
        }
        else if (_add.CoordinatesOutOfRange)
        {
            _body.Children.Add(Warning("", _s["Coordinates out of range"]));
        }
        else if (_add.SearchFailed)
        {
            _body.Children.Add(Warning("", _s["Couldn’t search — check your connection"]));
        }
        else if (_add.Results.Count > 0)
        {
            var list = new ListView { SelectionMode = ListViewSelectionMode.None, IsItemClickEnabled = true, MaxHeight = 320 };
            foreach (var result in _add.Results) list.Items.Add(ResultItem(result));
            list.ItemClick += (_, e) =>
            {
                if (e.ClickedItem is FrameworkElement { Tag: GeocodingResult result }) Save(_add.PlaceFrom(result));
            };
            _body.Children.Add(list);
        }
        else if (_add.IsSearching)
        {
            _body.Children.Add(new ProgressRing { IsActive = true, HorizontalAlignment = HorizontalAlignment.Center });
        }
    }

    /// <summary>A search result's row: its name, then its area and country.</summary>
    /// <param name="result">The search result.</param>
    /// <returns>The row.</returns>
    private static FrameworkElement ResultItem(GeocodingResult result)
    {
        var panel = new StackPanel { Tag = result, Padding = new Thickness(0, 4, 0, 4) };
        panel.Children.Add(new TextBlock { Text = result.Name });
        var detail = string.Join(", ", new[] { result.Admin1, result.Country }.Where(p => !string.IsNullOrEmpty(p)));
        if (detail.Length > 0) panel.Children.Add(ScoreLineView.Secondary(detail, 12));
        return panel;
    }

    /// <summary>A warning line in the caution colour.</summary>
    /// <param name="glyph">The Segoe Fluent Icons glyph.</param>
    /// <param name="text">The warning.</param>
    /// <returns>The line.</returns>
    private static FrameworkElement Warning(string glyph, string text)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        var brush = (Microsoft.UI.Xaml.Media.Brush)Application.Current.Resources["SystemFillColorCautionBrush"];
        row.Children.Add(new FontIcon { Glyph = glyph, FontSize = 16, Foreground = brush });
        row.Children.Add(new TextBlock { Text = text, Foreground = brush, TextWrapping = TextWrapping.Wrap });
        return row;
    }

    /// <summary>Saves the place, shows it and closes the dialog.</summary>
    /// <param name="place">The place.</param>
    private void Save(AstroForecast.Core.Models.Place place)
    {
        _add.Add(place);
        Hide();
    }
}
