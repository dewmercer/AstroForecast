// windows/AstroForecast.App/Views/Cards.cs
//
// Purpose:
//   Settings-style building blocks: section headers, cards, combo boxes and icon buttons.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace AstroForecast.App.Views;

/// <summary>
/// Windows 11 Settings-style building blocks: section headers and cards with an icon, a title, an optional description
/// and a control on the right.
/// </summary>
internal static class Cards
{
    /// <summary>A section header.</summary>
    /// <param name="title">The header text.</param>
    /// <returns>The header.</returns>
    public static TextBlock Section(string title) => new()
    {
        Text = title,
        FontWeight = FontWeights.SemiBold,
        FontSize = 14,
        Margin = new Thickness(1, 20, 0, 6),
    };

    /// <summary>A settings card: an icon, a title, an optional description and a control on the right (named after the title for screen readers).</summary>
    /// <param name="glyph">The Segoe Fluent Icons glyph.</param>
    /// <param name="title">The card's title.</param>
    /// <param name="description">A line under the title, or null.</param>
    /// <param name="control">The control on the right, or null.</param>
    /// <returns>The card.</returns>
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

    /// <summary>A card's background and border, around any content.</summary>
    /// <param name="child">The content.</param>
    /// <returns>The framed content.</returns>
    public static Border Frame(UIElement child) => new()
    {
        Child = child,
        CornerRadius = new CornerRadius(6),
        BorderThickness = new Thickness(1),
        Margin = new Thickness(0, 0, 0, 4),
        Background = (Brush)Application.Current.Resources["CardBackgroundFillColorDefaultBrush"],
        BorderBrush = (Brush)Application.Current.Resources["CardStrokeColorDefaultBrush"],
    };

    /// <summary>A combo box over a list of options, selecting the one whose value equals <c>selected</c>.</summary>
    /// <param name="options">The choices, each a label and a value.</param>
    /// <param name="selected">The value selected at first.</param>
    /// <param name="changed">Called with the value chosen.</param>
    /// <returns>The combo box.</returns>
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

    /// <summary>A subtle icon button with a tooltip and screen-reader name.</summary>
    /// <param name="glyph">The Segoe Fluent Icons glyph.</param>
    /// <param name="name">The button's name.</param>
    /// <param name="click">Called when it is clicked.</param>
    /// <param name="enabled">Whether it is enabled; true by default.</param>
    /// <returns>The button.</returns>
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
