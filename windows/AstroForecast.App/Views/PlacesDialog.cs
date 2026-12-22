// windows/AstroForecast.App/Views/PlacesDialog.cs
//
// Purpose:
//   The Places dialog: the current location and saved places, with rename, light pollution, move and
//   delete.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.ComponentModel;
using AstroForecast.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace AstroForecast.App.Views;

/// <summary>
/// Manage places: the current location, then saved places with rename, move and delete. "Add a place" closes this
/// dialog and asks the window to open the add-place dialog (WinUI shows one dialog at a time).
/// </summary>
internal sealed class PlacesDialog : ContentDialog
{
    /// <summary>The places' rows and actions.</summary>
    private readonly PlacesViewModel _places;
    /// <summary>The text lookup.</summary>
    private readonly IStrings _s;
    /// <summary>The place rows.</summary>
    private readonly StackPanel _list = new() { Spacing = 0 };
    /// <summary>The location-access message, when access is off.</summary>
    private readonly StackPanel _location = new() { Spacing = 8, Margin = new Thickness(0, 0, 0, 12) };

    /// <summary>Whether "Add a place" was chosen.</summary>
    public bool AddRequested { get; private set; }

    /// <summary>Builds the dialog; it follows the places' changes.</summary>
    /// <param name="places">The places view model.</param>
    /// <param name="strings">The text lookup.</param>
    /// <param name="root">The window's XAML root the dialog opens over.</param>
    public PlacesDialog(PlacesViewModel places, IStrings strings, XamlRoot root)
    {
        _places = places;
        _s = strings;
        XamlRoot = root;
        Title = strings["Places"];
        PrimaryButtonText = strings["Add a place"];
        CloseButtonText = strings["Done"];
        DefaultButton = ContentDialogButton.Close;
        PrimaryButtonClick += (_, _) => AddRequested = true;

        var content = new StackPanel { MinWidth = 440 };
        content.Children.Add(_location);
        content.Children.Add(new ScrollViewer { Content = _list, MaxHeight = 420, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
        content.Children.Add(new TextBlock
        {
            Text = strings["Use a place’s light bulb button to set its light pollution (Bortle class), which caps the deep-sky score. A class marked automatic comes from lightpollutionmap.info; choose one yourself to replace it."],
            TextWrapping = TextWrapping.Wrap,
            FontSize = 12,
            Foreground = Look.Secondary,
            Margin = new Thickness(0, 8, 0, 0),
        });
        content.Children.Add(new HyperlinkButton
        {
            Content = "lightpollutionmap.info",
            NavigateUri = new Uri("https://www.lightpollutionmap.info"),
            Padding = new Thickness(0, 4, 0, 0),
        });
        Content = content;

        PropertyChangedEventHandler changed = (_, _) => Build();
        places.PropertyChanged += changed;
        Closed += (_, _) => places.PropertyChanged -= changed;
        Build();
    }

    /// <summary>Rebuilds the location message and the place rows.</summary>
    private void Build()
    {
        _location.Children.Clear();
        if (_places.LocationMessage is { } message)
        {
            _location.Children.Add(new InfoBar
            {
                IsOpen = true,
                IsClosable = false,
                Severity = InfoBarSeverity.Informational,
                Message = message,
                ActionButton = OpenLocationSettings(),
            });
        }

        _list.Children.Clear();
        if (_places.Rows.Count == 0)
        {
            _list.Children.Add(ScoreLineView.Secondary(_s["No places yet"], 14));
            return;
        }
        foreach (var row in _places.Rows) _list.Children.Add(Row(row));
    }

    /// <summary>A button that opens Windows' location privacy settings.</summary>
    /// <returns>The button.</returns>
    private Button OpenLocationSettings()
    {
        var button = new Button { Content = _s["Open Settings"] };
        button.Click += async (_, _) => await Windows.System.Launcher.LaunchUriAsync(new Uri("ms-settings:privacy-location"));
        return button;
    }

    /// <summary>A place's card: its icon, name and detail, and for a saved place the rename, light pollution, move and delete buttons.</summary>
    /// <param name="row">The place's row.</param>
    /// <returns>The card.</returns>
    private FrameworkElement Row(PlaceRowViewModel row)
    {
        var grid = new Grid { ColumnSpacing = 8, Padding = new Thickness(12, 8, 8, 8) };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        grid.Children.Add(new FontIcon
        {
            Glyph = row.IsCurrentLocation ? "" : "",
            FontSize = 16,
            VerticalAlignment = VerticalAlignment.Center,
        });
        var text = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        text.Children.Add(new TextBlock { Text = row.Name, TextTrimming = TextTrimming.CharacterEllipsis });
        text.Children.Add(ScoreLineView.Secondary(row.IsCurrentLocation
            ? row.Detail + " · " + _s["Your current location can’t be renamed or removed."]
            : row.Detail, 12));
        Grid.SetColumn(text, 1);
        grid.Children.Add(text);

        if (row.CanEdit)
        {
            var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 2 };
            var rename = Cards.IconButton("", _s["Rename"], (_, _) => { });
            rename.Flyout = RenameFlyout(row);
            actions.Children.Add(rename);
            var bortle = Cards.IconButton("\uEA80", _s["Light pollution"], (_, _) => { });
            bortle.Flyout = BortleFlyout(row);
            actions.Children.Add(bortle);
            actions.Children.Add(Cards.IconButton("", _s["Move up"], (_, _) => _places.MoveUp(row.Id), row.CanMoveUp));
            actions.Children.Add(Cards.IconButton("", _s["Move down"], (_, _) => _places.MoveDown(row.Id), row.CanMoveDown));
            actions.Children.Add(Cards.IconButton("", _s["Delete"], (_, _) => _places.Delete(row.Id)));
            Grid.SetColumn(actions, 2);
            grid.Children.Add(actions);
        }
        return Cards.Frame(grid);
    }

    /// <summary>Not set, or a Bortle class 1–9; the current one is checked.</summary>
    /// <param name="row">The place's row.</param>
    /// <returns>The menu.</returns>
    private MenuFlyout BortleFlyout(PlaceRowViewModel row)
    {
        var flyout = new MenuFlyout();
        foreach (var option in _places.BortleOptions)
        {
            var item = new ToggleMenuFlyoutItem { Text = option.Label, IsChecked = option.Value == row.Bortle };
            item.Click += (_, _) => _places.SetBortle(row.Id, option.Value);
            flyout.Items.Add(item);
        }
        return flyout;
    }

    /// <summary>A flyout to rename a place; Enter or the button saves.</summary>
    /// <param name="row">The place's row.</param>
    /// <returns>The flyout.</returns>
    private Flyout RenameFlyout(PlaceRowViewModel row)
    {
        var flyout = new Flyout();
        var box = new TextBox { Text = row.Name, Header = _s["Rename place"], PlaceholderText = _s["Name"], MinWidth = 260 };
        var save = new Button { Content = _s["Rename"], Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        /// <summary>Renames the place and closes the flyout.</summary>
        void Commit()
        {
            _places.Rename(row.Id, box.Text);
            flyout.Hide();
        }
        save.Click += (_, _) => Commit();
        box.KeyDown += (_, e) =>
        {
            if (e.Key != Windows.System.VirtualKey.Enter) return;
            e.Handled = true;
            Commit();
        };
        var panel = new StackPanel { Spacing = 8 };
        panel.Children.Add(box);
        panel.Children.Add(save);
        flyout.Content = panel;
        flyout.Opened += (_, _) => { box.Focus(FocusState.Programmatic); box.SelectAll(); };
        return flyout;
    }
}
