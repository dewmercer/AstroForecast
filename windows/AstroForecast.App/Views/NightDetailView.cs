// windows/AstroForecast.App/Views/NightDetailView.cs
//
// Purpose:
//   The night detail: header lines, both scores, the hourly grid, its legend and "What's up".
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.ViewModels;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Path = Microsoft.UI.Xaml.Shapes.Path;

namespace AstroForecast.App.Views;

/// <summary>
/// Hour-by-hour conditions from dusk to dawn, as the Mac's night detail: header lines, both scores in full, the hourly
/// grid and its legend. Columns stretch (up to 64) across a wide pane and scroll horizontally when the night doesn't
/// fit.
/// </summary>
public sealed class NightDetailView : UserControl
{
    /// <summary>The row labels' width, in effective pixels.</summary>
    private const double LabelWidth = 104;
    /// <summary>The standard hour column width.</summary>
    private const double ColumnWidth = 44;
    /// <summary>
    /// The widest a stretched column gets, so a short night doesn't spread a few columns across the view.
    /// </summary>
    private const double MaxStretchedColumnWidth = 64;
    /// <summary>Each row's height, in effective pixels.</summary>
    private const double RowHeight = 30;

    /// <summary>Backs <c>Model</c>.</summary>
    private NightDetailViewModel? _model;

    /// <summary>The label of the copy button ("Copy forecast"), set by the window from its strings.</summary>
    public string CopyLabel { get; set; } = "Copy forecast";
    /// <summary>The hour columns side by side, each told whether its neighbours are framed.</summary>
    private readonly List<FrameworkElement> _columns = [];
    /// <summary>
    /// The grid's height is fixed by its rows, so a GeometryReader can give it the available width on the first layout
    /// pass, with no measure-then-relayout flicker between scrolling and stretched.
    /// </summary>
    private Grid? _grid;

    /// <summary>Creates the view; a theme change rebuilds it and a resize re-lays the columns.</summary>
    public NightDetailView()
    {
        ActualThemeChanged += (_, _) => Build();
        SizeChanged += (_, _) => LayoutColumns();
    }

    /// <summary>The night shown; setting it rebuilds the view.</summary>
    public NightDetailViewModel? Model
    {
        get => _model;
        set
        {
            _model = value;
            Build();
        }
    }

    /// <summary>Builds the page: the title and copy button, the darkness and Moon lines, both scores, the grid, its legend and "What's up".</summary>
    private void Build()
    {
        _columns.Clear();
        _grid = null;
        if (_model is not { } m)
        {
            Content = null;
            return;
        }
        var dark = Look.IsDark(this);
        var page = new StackPanel { Spacing = 16 };

        var header = new StackPanel { Spacing = 8 };
        var titleRow = new Grid();
        titleRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        titleRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        titleRow.Children.Add(new TextBlock { Text = m.Title, FontSize = 24, FontWeight = FontWeights.SemiBold });
        if (m.ShareText is { } share)
        {
            var copy = Cards.IconButton("\uE8C8", CopyLabel, (_, _) =>
            {
                var package = new Windows.ApplicationModel.DataTransfer.DataPackage();
                package.SetText(share);
                Windows.ApplicationModel.DataTransfer.Clipboard.SetContent(package);
            });
            Grid.SetColumn(copy, 1);
            titleRow.Children.Add(copy);
        }
        header.Children.Add(titleRow);
        header.Children.Add(ScoreLineView.Secondary(m.DarknessLine, 14));
        header.Children.Add(ScoreLineView.Secondary(m.MoonLine, 14));
        header.Children.Add(ScoreLineView.Build(m.Planetary, full: true, dark));
        header.Children.Add(ScoreLineView.Build(m.DeepSky, full: true, dark));
        if (m.LowConfidenceText is { } low) header.Children.Add(ScoreLineView.Secondary(low, 12));
        if (m.TimeZoneNote is { } note) header.Children.Add(ScoreLineView.Secondary(note, 12));
        page.Children.Add(header);

        page.Children.Add(HourlyGrid(m, dark));

        var legend = new StackPanel { Spacing = 4 };
        foreach (var line in m.Legend) legend.Children.Add(ScoreLineView.Secondary(line, 12));
        if (m.WindowLegend is { } windowLegend)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
            row.Children.Add(new Rectangle { Width = 14, Height = 3, Fill = Look.Accent(), VerticalAlignment = VerticalAlignment.Center });
            row.Children.Add(ScoreLineView.Secondary(windowLegend, 12));
            legend.Children.Add(row);
        }
        if (m.TwilightLegend is { } twilightLegend) legend.Children.Add(ScoreLineView.Secondary(twilightLegend, 12));
        if (m.DewLegend is { } dew)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
            row.Children.Add(DewSymbol());
            row.Children.Add(ScoreLineView.Secondary(dew, 12));
            legend.Children.Add(row);
        }
        page.Children.Add(legend);

        if (m.SkyHeading is { } heading)
        {
            var sky = new StackPanel { Spacing = 6, Margin = new Thickness(0, 8, 0, 0) };
            sky.Children.Add(new TextBlock { Text = heading, FontSize = 16, FontWeight = FontWeights.SemiBold });
            foreach (var line in m.Sky)
            {
                var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
                row.Children.Add(new FontIcon
                {
                    Glyph = line.Kind switch
                    {
                        SkyLineKind.Eclipse => "\uE708",
                        SkyLineKind.Shower => "\uE734",
                        SkyLineKind.DeepSky => "\uE909",
                        _ => "\uE7B5",
                    },
                    FontSize = 14,
                    Foreground = Look.Secondary,
                });
                row.Children.Add(new TextBlock
                {
                    Text = line.Text,
                    TextWrapping = TextWrapping.Wrap,
                    Foreground = line.Kind == SkyLineKind.Nothing ? Look.Secondary : null,
                });
                sky.Children.Add(row);
            }
            page.Children.Add(sky);
        }
        Content = page;
        LayoutColumns();
    }

    /// <summary>The hourly grid: fixed row labels, then the hour columns in a horizontal scroller.</summary>
    /// <param name="m">The night's detail.</param>
    /// <param name="dark">True for the dark theme.</param>
    /// <returns>The grid.</returns>
    private FrameworkElement HourlyGrid(NightDetailViewModel m, bool dark)
    {
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(LabelWidth) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        var labels = new StackPanel();
        foreach (var row in m.Rows)
        {
            labels.Children.Add(new TextBlock
            {
                Text = row.Title,
                FontSize = 12,
                Height = RowHeight,
                Foreground = Look.Secondary,
                VerticalAlignment = VerticalAlignment.Center,
                Padding = new Thickness(0, 7, 4, 0),
                TextTrimming = TextTrimming.CharacterEllipsis,
            });
        }
        grid.Children.Add(labels);

        var columns = new StackPanel { Orientation = Orientation.Horizontal };
        foreach (var column in m.Columns)
        {
            var stack = new StackPanel { Background = column.TwilightShade > 0 ? Look.Twilight(column.TwilightShade) : null };
            for (var i = 0; i < column.Cells.Count; i++)
            {
                var cell = Cell(m.Rows[i].Kind, column.Cells[i], dark);
                // The cell's margin counts towards its row, so each row is RowHeight, the same as its label.
                cell.Height = RowHeight - cell.Margin.Top - cell.Margin.Bottom;
                cell.Opacity = m.Rows[i].IsFaded ? 0.5 : 1;
                stack.Children.Add(cell);
            }
            // Hours outside the observation windows are dimmed.
            stack.Opacity = column.IsInWindows ? 1 : 0.35;
            // The scored hours are framed and faintly filled; the window bar runs along the top of the window hours.
            var holder = new Grid { Background = column.IsScored ? Look.Shade(0.06, dark) : null };
            holder.Children.Add(stack);
            if (column.ShowsWindowBar)
                holder.Children.Add(new Rectangle { Height = 3, Fill = Look.Accent(), VerticalAlignment = VerticalAlignment.Top });
            if (column.IsScored)
                holder.Children.Add(new Border
                {
                    BorderBrush = Look.Frame(dark),
                    BorderThickness = new Thickness(column.FramedBefore ? 0 : 1.5, 1.5, column.FramedAfter ? 0 : 1.5, 1.5),
                });
            if (column.AccessibilityValue is { } value) AutomationProperties.SetHelpText(holder, value);
            _columns.Add(holder);
            columns.Children.Add(holder);
        }
        var scroller = new ScrollViewer
        {
            HorizontalScrollMode = ScrollMode.Enabled,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
            VerticalScrollMode = ScrollMode.Disabled,
            VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
            Content = columns,
            Padding = new Thickness(0, 0, 0, 12),
        };
        Grid.SetColumn(scroller, 1);
        grid.Children.Add(scroller);
        _grid = grid;
        return grid;
    }

    /// <summary>
    /// Stretches the columns to fill the pane, up to 64 each, or keeps them at 44 and lets the grid scroll.
    /// </summary>
    private void LayoutColumns()
    {
        if (_grid is null || _columns.Count == 0) return;
        var available = ActualWidth - LabelWidth;
        var stretched = available / _columns.Count;
        var width = stretched >= ColumnWidth ? Math.Min(stretched, MaxStretchedColumnWidth) : ColumnWidth;
        foreach (var column in _columns) column.Width = width;
    }

    /// <summary>One grid cell: a rating colour, a shade, a placeholder or the dew symbol, with the seeing range as a tooltip.</summary>
    /// <param name="kind">The row.</param>
    /// <param name="cell">The cell.</param>
    /// <param name="dark">True for the dark theme.</param>
    /// <returns>The cell's element.</returns>
    private static FrameworkElement Cell(GridRowKind kind, GridCell cell, bool dark)
    {
        if (cell.IsDew)
        {
            var symbol = DewSymbol();
            symbol.HorizontalAlignment = HorizontalAlignment.Center;
            symbol.VerticalAlignment = VerticalAlignment.Center;
            AutomationProperties.SetName(symbol, "Dew");
            return new Grid { Children = { symbol } };
        }

        var text = new TextBlock
        {
            Text = cell.Text,
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
            FontSize = 12,
        };
        if (kind == GridRowKind.Hour) text.FontWeight = FontWeights.SemiBold;
        if (cell.IsPlaceholder) text.Foreground = Look.Secondary;
        if (cell.Rating is { } rating)
        {
            text.FontSize = 14;
            text.FontWeight = FontWeights.SemiBold;
            text.Foreground = Look.Rating(rating, dark);
        }

        var border = new Border { Child = text, Margin = new Thickness(1), CornerRadius = new CornerRadius(cell.IsHighlighted ? 4 : 0) };
        if (cell.IsHighlighted) border.Background = Look.Highlight();
        else if (cell.Shade > 0) border.Background = Look.Shade(cell.Shade, dark);
        if (cell.Tooltip is { } tip) ToolTipService.SetToolTip(border, tip);
        return border;
    }

    /// <summary>A muted blue drop, marking dew on optics in the grid and its legend.</summary>
    /// <returns>The drop.</returns>
    private static FrameworkElement DewSymbol()
    {
        // A point at the top, curving out to a round base: two Béziers and an arc.
        var figure = new PathFigure { StartPoint = new Windows.Foundation.Point(5, 0), IsClosed = true, IsFilled = true };
        figure.Segments.Add(new BezierSegment
        {
            Point1 = new Windows.Foundation.Point(5, 0), Point2 = new Windows.Foundation.Point(0, 6.5),
            Point3 = new Windows.Foundation.Point(0, 9.5),
        });
        figure.Segments.Add(new ArcSegment
        {
            Point = new Windows.Foundation.Point(10, 9.5), Size = new Windows.Foundation.Size(5, 5),
            SweepDirection = SweepDirection.Counterclockwise,
        });
        figure.Segments.Add(new BezierSegment
        {
            Point1 = new Windows.Foundation.Point(10, 6.5), Point2 = new Windows.Foundation.Point(5, 0),
            Point3 = new Windows.Foundation.Point(5, 0),
        });
        var geometry = new PathGeometry();
        geometry.Figures.Add(figure);
        return new Path { Width = 10, Height = 15, Stretch = Stretch.Uniform, Fill = new SolidColorBrush(Look.Dew), Data = geometry };
    }
}
