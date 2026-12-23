// windows/AstroForecast.App/Views/LocationNoticeDialog.cs
//
// Purpose:
//   The dialog shown when location access is refused and there are no places: places have to be added by
//   hand.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace AstroForecast.App.Views;

/// <summary>
/// Explains that, without location access, places have to be added by hand, and that Rome is added to start with.
/// Only its Continue button closes it (Escape does nothing).
/// </summary>
internal sealed class LocationNoticeDialog : ContentDialog
{
    /// <summary>Builds the dialog.</summary>
    /// <param name="strings">The text lookup.</param>
    /// <param name="root">The window's XAML root the dialog opens over.</param>
    public LocationNoticeDialog(IStrings strings, XamlRoot root)
    {
        XamlRoot = root;
        Title = strings["Add your own places"];
        PrimaryButtonText = strings["Continue"];
        DefaultButton = ContentDialogButton.Primary;

        var content = new StackPanel { Spacing = 12, MaxWidth = 440 };
        content.Children.Add(Paragraph(strings["You didn’t allow location access, so you need to add the places you want forecasts for yourself. Use the place menu at the top of the screen."]));
        content.Children.Add(Paragraph(strings["To get you started, Rome, Italy will be added to your places."]));
        content.Children.Add(ScoreLineView.Secondary(strings["Location access is off. You can turn it on in Settings."], 12));
        Content = content;

        Closing += (_, e) => e.Cancel = e.Result != ContentDialogResult.Primary;
    }

    /// <summary>A wrapping paragraph.</summary>
    /// <param name="text">The text.</param>
    /// <returns>The text block.</returns>
    private static TextBlock Paragraph(string text) => new() { Text = text, TextWrapping = TextWrapping.Wrap };
}
