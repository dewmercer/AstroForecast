// AstroForecast/Places/LocationNoticeView.swift
//
// Purpose:
//   The screen shown when location access was refused: places have to be added by hand. Continue is the
//   only way out.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import SwiftUI

/// Explains that, without location access, places have to be added by hand. Its Continue button is the only way to
/// close it: a full screen on iPhone and iPad, a sheet on the Mac.
struct LocationNoticeView: View {
    /// Whether Rome is about to be added. Kept from when the screen opened, so the text doesn't change while it closes.
    @State private var addsDefaultPlace: Bool
    /// Runs when Continue is pressed.
    private let onContinue: () -> Void

    /// Creates the screen.
    /// - Parameters:
    ///   - addsDefaultPlace: Whether Continue adds Rome, because there are no places.
    ///   - onContinue: Runs when Continue is pressed.
    init(addsDefaultPlace: Bool, onContinue: @escaping () -> Void) {
        _addsDefaultPlace = State(initialValue: addsDefaultPlace)
        self.onContinue = onContinue
    }

    /// The view's content.
    var body: some View {
        #if os(iOS)
        // Scrolls when large text doesn't fit; the button stays in view.
        ScrollView {
            message.padding(32).padding(.top, 48)
        }
        .frame(maxWidth: .infinity)
        .safeAreaInset(edge: .bottom) {
            continueButton
                .controlSize(.large)
                .padding(24)
                .frame(maxWidth: .infinity)
                .background(.bar)
        }
        .preferredColorScheme(.dark)
        #else
        VStack(spacing: 24) {
            message
            continueButton
        }
        .padding(32)
        .frame(width: 440)
        .interactiveDismissDisabled()
        .preferredColorScheme(.dark)
        #endif
    }

    /// The icon, title and explanation.
    private var message: some View {
        VStack(spacing: 16) {
            Image(systemName: "location.slash")
                .font(.system(size: 52))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Add your own places", comment: "Title of the screen shown when location access was refused")
                .font(.title2.weight(.bold))
            Text(
                "You didn’t allow location access, so you need to add the places you want forecasts for yourself. Use the place menu at the top of the screen.",
                comment: "Explanation on the screen shown when location access was refused"
            )
            if addsDefaultPlace {
                Text(
                    "To get you started, Rome, Italy will be added to your places.",
                    comment: "On the screen shown when location access was refused and there are no places"
                )
            }
            Text("Location access is off. You can turn it on in Settings.", comment: "Shown when location permission was denied")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 480)
    }

    /// Closes the screen; Return presses it.
    private var continueButton: some View {
        Button(action: onContinue) {
            Text("Continue", comment: "Button: close the screen shown when location access was refused")
                #if os(iOS)
                .frame(maxWidth: 360)
                #endif
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
    }
}
