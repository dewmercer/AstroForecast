// AstroForecast/Settings/SettingsView.swift
//
// Purpose:
//   The Settings screen (a sheet on iOS, the Settings window on the Mac): units, time display, clock,
//   weather model, the Moon, observing, the evening alert, reset and About.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI

/// Units, time display, the evening notification and About. On iOS a sheet with its own navigation;
/// on the Mac the content of the Settings window (⌘,), where About is in the app menu instead.
struct SettingsView: View {
    /// The app's model.
    let model: AppModel
    /// True while the permission prompt is up, so the toggle stays on until the answer arrives.
    @State private var requestingPermission = false
    /// True when notification permission was refused.
    @State private var permissionDenied = false
    /// True while the reset confirmation is up.
    @State private var confirmingReset = false
    /// Closes the sheet.
    @Environment(\.dismiss) private var dismiss
    /// Opens a URL.
    @Environment(\.openURL) private var openURL

    /// The settings.
    private var settings: AppSettings { model.settings }

    /// The view's content.
    var body: some View {
        #if os(iOS)
        NavigationStack {
            form
                .navigationTitle(Text("Settings", comment: "Title of the settings screen"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button { dismiss() } label: { Text("Done", comment: "Button: close settings") }
                    }
                }
        }
        .preferredColorScheme(.dark)
        #else
        form
            .formStyle(.grouped)
            .frame(width: 460)
            .preferredColorScheme(.dark)
        #endif
    }

    /// The settings form, shared by both platforms.
    private var form: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Picker(selection: $settings.temperatureUnit) {
                    Text("Automatic (region)", comment: "Unit choice: follow the device's region").tag(UnitTemperature?.none)
                    ForEach(AppSettings.temperatureUnits, id: \.key) { choice in
                        Text(verbatim: Formatters.unitName(choice.unit)).tag(Optional(choice.unit))
                    }
                } label: {
                    Text("Temperature", comment: "Setting: temperature unit")
                }
                Picker(selection: $settings.speedUnit) {
                    Text("Automatic (region)", comment: "Unit choice: follow the device's region").tag(UnitSpeed?.none)
                    ForEach(AppSettings.speedUnits, id: \.key) { choice in
                        Text(verbatim: Formatters.unitName(choice.unit)).tag(Optional(choice.unit))
                    }
                } label: {
                    Text("Speed", comment: "Setting: speed unit for wind and jet stream")
                }
                Picker(selection: $settings.coordinateFormat) {
                    Text("Decimal", comment: "Coordinate format: decimal degrees").tag(CoordinateFormat.decimal)
                    Text("Degrees, minutes, seconds", comment: "Coordinate format: degrees, minutes, seconds")
                        .tag(CoordinateFormat.degreesMinutesSeconds)
                } label: {
                    Text("Coordinates", comment: "Setting: coordinate format")
                }
            } header: {
                Text("Units", comment: "Settings section: units")
            } footer: {
                Text("Speed applies to both surface wind and the jet stream.", comment: "Footer of the units section")
            }

            Section {
                Picker(selection: $settings.timeDisplay) {
                    Text("Local", comment: "Time display: each place's own time").tag(TimeDisplay.local)
                    Text("UTC", comment: "Time display: Coordinated Universal Time").tag(TimeDisplay.utc)
                } label: {
                    Text("Time display", comment: "Setting: show times in local time or UTC")
                }
                Picker(selection: $settings.clock) {
                    Text("System setting", comment: "Clock choice: follow the device's 12- or 24-hour setting")
                        .tag(ClockFormat?.none)
                    Text("12-hour", comment: "Clock choice: 12-hour times, e.g. 6:00 PM").tag(ClockFormat?.some(.twelveHour))
                    Text("24-hour", comment: "Clock choice: 24-hour times, e.g. 18:00").tag(ClockFormat?.some(.twentyFourHour))
                } label: {
                    Text("Clock", comment: "Setting: show times on a 12- or 24-hour clock")
                }
            } footer: {
                Text("Local shows each place’s own time.", comment: "Footer of the time display setting")
            }

            Section {
                Picker(selection: $settings.weatherModel) {
                    ForEach(WeatherModel.allCases, id: \.self) { model in
                        model.name.tag(model)
                    }
                } label: {
                    Text("Weather model", comment: "Setting: the Open-Meteo weather model forecasts come from")
                }
            } footer: {
                Text(
                    "Best match picks the most suitable model for each place. Any other model is filled in from best match where it has no data.",
                    comment: "Footer of the weather model setting"
                )
            }

            Section {
                Toggle(isOn: $settings.ignoreMoonForDeepSky) {
                    Text("Ignore the Moon for deep sky", comment: "Toggle: score deep sky without the Moon's light")
                }
            } footer: {
                Text(
                    "For narrowband imaging or when the Moon will be behind trees or buildings. Moon rows stay visible.",
                    comment: "Footer of the ignore-the-Moon setting"
                )
            }

            Section {
                Toggle(isOn: $settings.autoBortle) {
                    Text("Set Bortle class automatically", comment: "Toggle: look up each place's light pollution class")
                }
            } footer: {
                Text(
                    "Looks up each place’s sky brightness on lightpollutionmap.info. Classes you set yourself are never changed.",
                    comment: "Footer of the automatic Bortle class setting"
                )
            }

            ObservingSection(settings: settings)

            #if os(iOS)
            // The evening alert needs background checks, which only iOS runs.
            notificationsSection
            #endif

            resetSection

            #if os(iOS)

            Section {
                NavigationLink {
                    AboutView()
                } label: {
                    Text("About", comment: "Settings row: open the About screen")
                }
            }
            #endif
        }
        #if os(iOS)
        .onChange(of: settings.notificationRule) {
            model.alertRuleChanged()
        }
        #endif
        .onChange(of: settings.weatherModel) {
            model.weatherModelChanged()
        }
        .onChange(of: settings.ignoreMoonForDeepSky) {
            model.scoringOptionsChanged()
        }
        .onChange(of: settings.nightRating) {
            model.scoringOptionsChanged()
        }
    }

    // MARK: Reset

    /// The Reset Settings button and its confirmation.
    private var resetSection: some View {
        Section {
            Button(role: .destructive) {
                confirmingReset = true
            } label: {
                Text("Reset Settings", comment: "Button: put every setting back to its default")
            }
            .confirmationDialog(
                Text("Reset all settings to their defaults?", comment: "Title of the reset settings confirmation"),
                isPresented: $confirmingReset, titleVisibility: .visible
            ) {
                Button(role: .destructive) {
                    permissionDenied = false
                    settings.resetToDefaults()
                } label: {
                    Text("Reset Settings", comment: "Button: put every setting back to its default")
                }
            }
        } footer: {
            Text("Your places and observing log are kept.", comment: "Footer of the reset settings button")
        }
    }

    // MARK: Notifications

    #if os(iOS)
    /// The evening alert's settings (iOS only).
    @ViewBuilder private var notificationsSection: some View {
        @Bindable var settings = settings
        Section {
            Toggle(isOn: notificationsEnabled) {
                Text("Evening alert", comment: "Toggle: notify when tonight looks good")
            }
            .disabled(requestingPermission)
            if permissionDenied {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        "Notifications are off for AstroForecast. To get the evening alert, allow notifications in Settings.",
                        comment: "Shown when notification permission was denied"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        Text("Open Settings", comment: "Button: open the app's page in the Settings app")
                    }
                }
            }
            if settings.notificationRule.enabled {
                Picker(selection: $settings.notificationRule.placeID) {
                    Text("Current location", comment: "Alert place: the last known location").tag(UUID?.none)
                    ForEach(model.places.saved) { place in
                        Text(verbatim: place.name).tag(Optional(place.id))
                    }
                } label: {
                    Text("Place", comment: "Setting: which place the alert is for")
                }
                Picker(selection: $settings.notificationRule.scoreKind) {
                    Text(NightScoreKind.planetary.name).tag(ScoreKind.planetary)
                    Text(NightScoreKind.deepSky.name).tag(ScoreKind.deepSky)
                    Text("Either", comment: "Alert score: planetary or deep sky").tag(ScoreKind.either)
                } label: {
                    Text("Score", comment: "Setting: which score triggers the alert")
                }
                Picker(selection: $settings.notificationRule.threshold) {
                    ForEach(Rating.allCases.reversed(), id: \.self) { rating in
                        Text(rating.label).tag(rating)
                    }
                } label: {
                    Text("At least", comment: "Setting: the lowest rating that triggers the alert")
                }
                DatePicker(selection: alertTime, displayedComponents: .hourAndMinute) {
                    Text("Time", comment: "Setting: when the alert is delivered")
                }
                // On the app's clock, like every other time.
                .environment(\.locale, ClockFormat.locale(settings.clock))
                Toggle(isOn: $settings.notificationRule.bestNightOfWeek) {
                    Text("Best night this week", comment: "Toggle: also announce the coming week's best night")
                    Text("When a night in the coming week beats tonight", comment: "Subtitle of the best night this week toggle")
                }
            }
        } header: {
            Text("Notifications", comment: "Settings section: notifications")
        } footer: {
            Text(
                "iOS decides exactly when background checks run, so this alert may arrive earlier or later than the time you choose.",
                comment: "Footer of the notifications section"
            )
        }
    }

    /// The alert toggle: turning it on asks for permission first, and stays on only if granted.
    private var notificationsEnabled: Binding<Bool> {
        Binding(
            get: { settings.notificationRule.enabled || requestingPermission },
            set: { isOn in
                permissionDenied = false
                guard isOn else {
                    // AppSettings withdraws any pending alert.
                    settings.notificationRule.enabled = false
                    return
                }
                requestingPermission = true
                Task {
                    let granted = await settings.enableNotifications()
                    requestingPermission = false
                    permissionDenied = !granted
                }
            }
        )
    }

    /// The rule's hour and minute as today's date in the device's zone, for the time picker.
    private var alertTime: Binding<Date> {
        Binding(
            get: {
                let rule = settings.notificationRule
                return Calendar.current.date(bySettingHour: rule.hour, minute: rule.minute, second: 0, of: .now) ?? .now
            },
            set: { date in
                let components = Calendar.current.dateComponents([.hour, .minute], from: date)
                // One write, so the rule changes once.
                var rule = settings.notificationRule
                rule.hour = components.hour ?? rule.hour
                rule.minute = components.minute ?? rule.minute
                settings.notificationRule = rule
            }
        )
    }
    #endif
}
