using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;
using Windows.UI;

namespace AstroForecast.App.Views;

/// Colours and shades, per theme. Ratings use the Mac's hues on dark backgrounds and deeper ones on light, so every
/// rating stays legible in both themes.
internal static class Look
{
    private static readonly Color[] DarkRatings =
    [
        Rgb(1.0, 0.35, 0.35), Rgb(1.0, 0.62, 0.25), Rgb(1.0, 0.85, 0.3), Rgb(0.45, 0.88, 0.45), Rgb(0.35, 0.85, 1.0),
    ];

    private static readonly Color[] LightRatings =
    [
        Rgb(0.80, 0.13, 0.13), Rgb(0.80, 0.38, 0.0), Rgb(0.58, 0.45, 0.0), Rgb(0.12, 0.55, 0.18), Rgb(0.0, 0.45, 0.70),
    ];

    public static bool IsDark(FrameworkElement element) => element.ActualTheme == ElementTheme.Dark;

    public static Brush Rating(int rating, bool dark) =>
        new SolidColorBrush((dark ? DarkRatings : LightRatings)[Math.Clamp(rating, 1, 5) - 1]);

    /// A neutral overlay for cloud and haze cells: white on dark, black (lighter) on light.
    public static Brush Shade(double opacity, bool dark) =>
        new SolidColorBrush(dark ? WithAlpha(Colors.White, opacity) : WithAlpha(Colors.Black, opacity * 0.6));

    /// The twilight columns' blue tint.
    public static Brush Twilight(double opacity) => new SolidColorBrush(WithAlpha(Rgb(0.2, 0.45, 1.0), opacity));

    /// A best-window cell: the accent colour at 28%.
    public static Brush Highlight() =>
        new SolidColorBrush(WithAlpha(Application.Current.Resources["SystemAccentColor"] is Color c ? c : Colors.DodgerBlue, 0.28));

    /// The observation window bar: the accent colour.
    public static Brush Accent() =>
        new SolidColorBrush(Application.Current.Resources["SystemAccentColor"] is Color c ? c : Colors.DodgerBlue);

    /// The frame around the hours the scores were computed from: white on dark, black on light.
    public static Brush Frame(bool dark) => new SolidColorBrush(WithAlpha(dark ? Colors.White : Colors.Black, 0.85));

    public static Color Dew => Rgb(0.45, 0.62, 0.85);

    public static Brush Secondary => Theme("TextFillColorSecondaryBrush");
    public static Brush Primary => Theme("TextFillColorPrimaryBrush");

    private static Brush Theme(string key) => (Brush)Application.Current.Resources[key];

    private static Color Rgb(double r, double g, double b) =>
        Color.FromArgb(255, (byte)(r * 255), (byte)(g * 255), (byte)(b * 255));

    private static Color WithAlpha(Color c, double opacity) =>
        Color.FromArgb((byte)Math.Round(255 * Math.Clamp(opacity, 0, 1)), c.R, c.G, c.B);
}
