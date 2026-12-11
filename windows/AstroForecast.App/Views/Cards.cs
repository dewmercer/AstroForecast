using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace AstroForecast.App.Views;

/// Windows 11 Settings-style building blocks: section headers and cards with an icon, a title, an optional
/// description and a control on the right.
internal static class Cards
{
    public static TextBlock Section(string title) => new()
    {
        Text = title,
        FontWeight = FontWeights.SemiBold,
        FontSize = 14,
        Margin = new Thickness(1, 20, 0, 6),
    };

    public static FrameworkElement Card(string glyph, string title, string? description, FrameworkElement? control)
    {
        var grid = new Grid { ColumnSpacing = 16, MinHeight = 68, Padding = new Thickness(16, 12, 16, 12) };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        grid.Children.Add(new FontIcon { Glyph = glyph, FontSize = 20, VerticalAlignment = VerticalAlignment.Center });
        var text = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Spacing = 2 };
        text.Children.Add(new TextBlock { Text = title, TextWrapping = TextWrapping.Wrap });
        if (description is { Length: > 0 })
            text.Children.Add(new TextBlock
            {
                Text = description,
                FontSize = 12,
                TextWrapping = TextWrapping.Wrap,
                Foreground = Look.Secondary,
            });
        Grid.SetColumn(text, 1);
        grid.Children.Add(text);
        if (control is not null)
        {
            control.VerticalAlignment = VerticalAlignment.Center;
            Grid.SetColumn(control, 2);
            grid.Children.Add(control);
            Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(control, title);
        }
        return Frame(grid);
    }

    /// A card's background and border, around any content.
    public static Border Frame(UIElement child) => new()
    {
        Child = child,
        CornerRadius = new CornerRadius(6),
        BorderThickness = new Thickness(1),
        Margin = new Thickness(0, 0, 0, 4),
        Background = (Brush)Application.Current.Resources["CardBackgroundFillColorDefaultBrush"],
        BorderBrush = (Brush)Application.Current.Resources["CardStrokeColorDefaultBrush"],
    };

    /// A combo box over a list of options, selecting the one whose value equals `selected`.
    public static ComboBox Choice<T>(IReadOnlyList<(string Label, T Value)> options, T selected, Action<T> changed)
    {
        var box = new ComboBox { MinWidth = 200 };
        foreach (var (label, _) in options) box.Items.Add(label);
        box.SelectedIndex = Math.Max(0, options.ToList().FindIndex(o => Equals(o.Value, selected)));
        box.SelectionChanged += (_, _) =>
        {
            if (box.SelectedIndex >= 0) changed(options[box.SelectedIndex].Value);
        };
        return box;
    }

    public static Button IconButton(string glyph, string name, RoutedEventHandler click, bool enabled = true)
    {
        var button = new Button
        {
            Content = new FontIcon { Glyph = glyph, FontSize = 14 },
            Style = (Style)Application.Current.Resources["SubtleButtonStyle"],
            IsEnabled = enabled,
        };
        button.Click += click;
        ToolTipService.SetToolTip(button, name);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(button, name);
        return button;
    }
}
