// windows/AstroForecast.App/Views/NightCardView.cs
//
// Purpose:
//   A night in the list, and the score line shared with the night detail.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.ViewModels;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Shapes;

namespace AstroForecast.App.Views;

/// <summary>
/// One score: "Planetary ●●●●○ Turbulent air" (compact), or with the rating label, reason and best window (full).
/// </summary>
internal static class ScoreLineView
{
    /// <summary>The score name column's width, in effective pixels.</summary>
    public const double NameWidth = 96;

    /// <summary>Builds a score's line.</summary>
    /// <param name="line">The score.</param>
    /// <param name="full">True for the full form (tonight and the detail), false for the compact one.</param>
    /// <param name="dark">True for the dark theme.</param>
    /// <returns>The line.</returns>
    public static FrameworkElement Build(ScoreLineViewModel line, bool full, bool dark)
    {
        var grid = new Grid { ColumnSpacing = 10, RowSpacing = 2, Opacity = line.IsFaded ? 0.5 : 1 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(NameWidth) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        Add(grid, new TextBlock { Text = line.Name, TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center }, 0, 0);
        Add(grid, Dots(line.Rating, dark), 0, 1);
        if (full)
        {
            Add(grid, new TextBlock { Text = line.RatingLabel, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center }, 0, 2);
            var details = new StackPanel { Spacing = 2 };
            details.Children.Add(Secondary(line.Reason));
            if (line.BestWindow is { } window) details.Children.Add(Secondary(window));
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            Add(grid, details, 1, 1);
            Grid.SetColumnSpan(details, 2);
        }
        else
        {
            var reason = Secondary(line.Reason);
            reason.TextTrimming = TextTrimming.CharacterEllipsis;
            Add(grid, reason, 0, 2);
        }
        AutomationProperties.SetName(grid, $"{line.Name}: {line.RatingLabel}, {line.Reason}");
        return grid;
    }

    /// <summary>Five dots, the first <c>rating</c> of them filled.</summary>
    /// <param name="rating">The rating, 1–5.</param>
    /// <param name="dark">True for the dark theme.</param>
    /// <returns>The dots.</returns>
    public static FrameworkElement Dots(int rating, bool dark)
    {
        var dots = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 3, VerticalAlignment = VerticalAlignment.Center };
        for (var i = 1; i <= 5; i++)
        {
            var filled = i <= rating;
            dots.Children.Add(new Ellipse
            {
                Width = 10,
                Height = 10,
                StrokeThickness = 1.5,
                Stroke = filled ? Look.Rating(rating, dark) : Look.Secondary,
                Fill = filled ? Look.Rating(rating, dark) : null,
            });
        }
        return dots;
    }

    /// <summary>Secondary text that wraps.</summary>
    /// <param name="text">The text.</param>
    /// <param name="size">The font size; 13 by default.</param>
    /// <returns>The text block.</returns>
    public static TextBlock Secondary(string text, double size = 13) =>
        new() { Text = text, FontSize = size, Foreground = Look.Secondary, TextWrapping = TextWrapping.Wrap };

    /// <summary>Puts an element in a grid cell.</summary>
    /// <param name="grid">The grid.</param>
    /// <param name="element">The element.</param>
    /// <param name="row">The row.</param>
    /// <param name="column">The column.</param>
    private static void Add(Grid grid, FrameworkElement element, int row, int column)
    {
        Grid.SetRow(element, row);
        Grid.SetColumn(element, column);
        grid.Children.Add(element);
    }
}

/// <summary>
/// A night in the list: tonight's card, or a later night's row. Built in code from its view model, and rebuilt when the
/// theme changes so rating colours suit it.
/// </summary>
public sealed class NightCardView : UserControl
{
    /// <summary>Identifies the <c>Card</c> property; a change rebuilds the view.</summary>
    public static readonly DependencyProperty CardProperty = DependencyProperty.Register(
        nameof(Card), typeof(object), typeof(NightCardView), new PropertyMetadata(null, (d, _) => ((NightCardView)d).Build()));

    /// <summary>Creates the view; a theme change rebuilds it.</summary>
    public NightCardView() => ActualThemeChanged += (_, _) => Build();

    /// <summary>The night shown: a <c>NightCardViewModel</c>, or null for nothing.</summary>
    public object? Card
    {
        get => GetValue(CardProperty);
        set => SetValue(CardProperty, value);
    }

    /// <summary>Builds the card: the title and any low-confidence caption, tonight's darkness and Moon lines, both scores, and the time zone note.</summary>
    private void Build()
    {
        if (Card is not NightCardViewModel card)
        {
            Content = null;
            return;
        }
        var dark = Look.IsDark(this);
        var panel = new StackPanel { Spacing = card.IsTonight ? 8 : 6, Opacity = card.HasHours ? 1 : 0.6 };

        var header = new Grid();
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        header.Children.Add(new TextBlock
        {
            Text = card.Title,
            FontSize = card.IsTonight ? 20 : 15,
            FontWeight = card.IsTonight ? FontWeights.Bold : FontWeights.SemiBold,
            TextTrimming = TextTrimming.CharacterEllipsis,
        });
        if (card.LowConfidenceText is { } low)
        {
            var caption = ScoreLineView.Secondary(low, 12);
            caption.VerticalAlignment = VerticalAlignment.Center;
            Grid.SetColumn(caption, 1);
            header.Children.Add(caption);
        }
        panel.Children.Add(header);

        if (card.IsTonight)
        {
            var lines = new StackPanel { Spacing = 2 };
            lines.Children.Add(ScoreLineView.Secondary(card.DarknessLine));
            if (card.MoonLine is { } moon) lines.Children.Add(ScoreLineView.Secondary(moon));
            panel.Children.Add(lines);
        }

        if (card.NoHoursText is { } none)
        {
            panel.Children.Add(ScoreLineView.Secondary(none));
        }
        else
        {
            panel.Children.Add(ScoreLineView.Build(card.Planetary, card.IsTonight, dark));
            panel.Children.Add(ScoreLineView.Build(card.DeepSky, card.IsTonight, dark));
        }
        if (card.TimeZoneNote is { } note) panel.Children.Add(ScoreLineView.Secondary(note, 12));
        Content = panel;
    }
}
