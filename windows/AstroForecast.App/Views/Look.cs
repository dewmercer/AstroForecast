// windows/AstroForecast.App/Views/Look.cs
//
// Purpose:
//   Theme-aware colours and brushes for ratings, shades, twilight and frames.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;
using Windows.UI;

namespace AstroForecast.App.Views;

/// <summary>
/// Colours and shades, per theme. Ratings use the Mac's hues on dark backgrounds and deeper ones on light, so every
/// rating stays legible in both themes.
/// </summary>
internal static class Look
{
    /// <summary>Rating colours on dark backgrounds, Bad to Excellent.</summary>
    private static readonly Color[] DarkRatings =
    [
        Rgb(1.0, 0.35, 0.35), Rgb(1.0, 0.62, 0.25), Rgb(1.0, 0.85, 0.3), Rgb(0.45, 0.88, 0.45), Rgb(0.35, 0.85, 1.0),
    ];

    /// <summary>Rating colours on light backgrounds, Bad to Excellent.</summary>
    private static readonly Color[] LightRatings =
    [
        Rgb(0.80, 0.13, 0.13), Rgb(0.80, 0.38, 0.0), Rgb(0.58, 0.45, 0.0), Rgb(0.12, 0.55, 0.18), Rgb(0.0, 0.45, 0.70),
    ];

    /// <summary>Whether the element is showing the dark theme.</summary>
    /// <param name="element">The element.</param>
    /// <returns>True in the dark theme.</returns>
    public static bool IsDark(FrameworkElement element) => element.ActualTheme == ElementTheme.Dark;

    /// <summary>A rating's colour for the theme.</summary>
    /// <param name="rating">The rating, 1–5 (clamped).</param>
    /// <param name="dark">True for the dark theme.</param>
    /// <returns>The brush.</returns>
    public static Brush Rating(int rating, bool dark) =>
        new SolidColorBrush((dark ? DarkRatings : LightRatings)[Math.Clamp(rating, 1, 5) - 1]);

    /// <summary>A neutral overlay for cloud and haze cells: white on dark, black (lighter) on light.</summary>
    /// <param name="opacity">The overlay's opacity, 0–1.</param>
    /// <param name="dark">True for the dark theme.</param>
    /// <returns>The brush.</returns>
    public static Brush Shade(double opacity, bool dark) =>
        new SolidColorBrush(dark ? WithAlpha(Colors.White, opacity) : WithAlpha(Colors.Black, opacity * 0.6));

    /// <summary>The twilight columns' blue tint.</summary>
    /// <param name="opacity">The tint's opacity, 0–1.</param>
    /// <returns>The brush.</returns>
    public static Brush Twilight(double opacity) => new SolidColorBrush(WithAlpha(Rgb(0.2, 0.45, 1.0), opacity));

    /// <summary>A best-window cell: the accent colour at 28%.</summary>
    /// <returns>The brush.</returns>
    public static Brush Highlight() =>
        new SolidColorBrush(WithAlpha(Application.Current.Resources["SystemAccentColor"] is Color c ? c : Colors.DodgerBlue, 0.28));

    /// <summary>The observation window bar: the accent colour.</summary>
    /// <returns>The brush.</returns>
    public static Brush Accent() =>
        new SolidColorBrush(Application.Current.Resources["SystemAccentColor"] is Color c ? c : Colors.DodgerBlue);

    /// <summary>The frame around the hours the scores were computed from: white on dark, black on light.</summary>
    /// <param name="dark">True for the dark theme.</param>
    /// <returns>The brush.</returns>
    public static Brush Frame(bool dark) => new SolidColorBrush(WithAlpha(dark ? Colors.White : Colors.Black, 0.85));

    /// <summary>The dew symbol's colour.</summary>
    public static Color Dew => Rgb(0.45, 0.62, 0.85);

    /// <summary>The theme's secondary text brush.</summary>
    public static Brush Secondary => Theme("TextFillColorSecondaryBrush");
    /// <summary>The theme's primary text brush.</summary>
    public static Brush Primary => Theme("TextFillColorPrimaryBrush");

    /// <summary>A brush from the app's theme resources.</summary>
    /// <param name="key">The resource key.</param>
    /// <returns>The brush.</returns>
    private static Brush Theme(string key) => (Brush)Application.Current.Resources[key];

    /// <summary>An opaque colour from 0–1 components.</summary>
    /// <param name="r">Red, 0–1.</param>
    /// <param name="g">Green, 0–1.</param>
    /// <param name="b">Blue, 0–1.</param>
    /// <returns>The colour.</returns>
    private static Color Rgb(double r, double g, double b) =>
        Color.FromArgb(255, (byte)(r * 255), (byte)(g * 255), (byte)(b * 255));

    /// <summary>A colour with another opacity.</summary>
    /// <param name="c">The colour.</param>
    /// <param name="opacity">The opacity, 0–1 (clamped).</param>
    /// <returns>The colour.</returns>
    private static Color WithAlpha(Color c, double opacity) =>
        Color.FromArgb((byte)Math.Round(255 * Math.Clamp(opacity, 0, 1)), c.R, c.G, c.B);
}
