using System.ComponentModel;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace AstroForecast.App.Views;

/// Add a place by searching for it or typing coordinates (Ctrl+N). Picking a result, or "Use coordinates", saves the
/// place, shows it and closes the dialog.
internal sealed class AddPlaceDialog : ContentDialog
{
    private readonly AddPlaceViewModel _add;
    private readonly IStrings _s;
    private readonly TextBox _query;
    private readonly StackPanel _body = new() { Spacing = 8, MinHeight = 120 };
    private readonly TextBox _coordinateName;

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

    private static FrameworkElement ResultItem(GeocodingResult result)
    {
        var panel = new StackPanel { Tag = result, Padding = new Thickness(0, 4, 0, 4) };
        panel.Children.Add(new TextBlock { Text = result.Name });
        var detail = string.Join(", ", new[] { result.Admin1, result.Country }.Where(p => !string.IsNullOrEmpty(p)));
        if (detail.Length > 0) panel.Children.Add(ScoreLineView.Secondary(detail, 12));
        return panel;
    }

    private static FrameworkElement Warning(string glyph, string text)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        var brush = (Microsoft.UI.Xaml.Media.Brush)Application.Current.Resources["SystemFillColorCautionBrush"];
        row.Children.Add(new FontIcon { Glyph = glyph, FontSize = 16, Foreground = brush });
        row.Children.Add(new TextBlock { Text = text, Foreground = brush, TextWrapping = TextWrapping.Wrap });
        return row;
    }

    private void Save(AstroForecast.Core.Models.Place place)
    {
        _add.Add(place);
        Hide();
    }
}
