// AstroForecast/Forecast/ForecastView.swift
//
// Purpose:
//   The main screen: tonight's card and the following nights, as a sidebar beside the selected night's
//   detail (iPad, Mac) or a pushed list (iPhone), with the place menu, toolbar, errors and darkness
//   text.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI

/// The main screen: "Is tonight worth setting up?" plus the following nights.
/// At regular width (iPad) the nights are a sidebar beside the selected night's detail; at compact
/// width (iPhone, Slide Over, narrow Split View) tapping a night pushes its detail. The Mac always
/// shows the sidebar, with the place menu and buttons in the window toolbar.
struct ForecastView: View {
    /// The app's model.
    let model: AppModel
    #if os(iOS)
    /// Whether the settings sheet is up.
    @State private var showingSettings = false
    #endif
    /// When the night labels were last brought up to date; set at midnight, so an open screen turns to "This Morning".
    @State private var clock = Date.now
    /// Whether the observing log is up.
    @State private var showingLog = false
    /// Opens a URL.
    @Environment(\.openURL) private var openURL
    #if os(iOS)
    /// Compact (iPhone) or regular (iPad) width.
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    /// The forecast view model.
    private var forecast: ForecastViewModel { model.forecast }
    /// Location services.
    private var location: any LocationProviding { model.location }
    /// Always on the Mac, where the window is wide enough for the nights beside the detail.
    private var usesSplitView: Bool {
        #if os(iOS)
        horizontalSizeClass == .regular
        #else
        true
        #endif
    }

    /// The view's content.
    var body: some View {
        @Bindable var model = model
        navigation
            .preferredColorScheme(.dark)
            .updatesAtMidnight($clock, of: currentNight?.window)
            // The bindings clear the flags however a sheet is dismissed (Cancel, Done, Escape, a place added).
            .sheet(isPresented: $model.isAddingPlace, onDismiss: { model.checkLocationAccess() }) {
                AddPlaceView(model: model)
            }
            .sheet(isPresented: $model.isShowingPlaces, onDismiss: model.placesSheetDismissed) {
                PlacesView(model: model)
            }
            #if os(iOS)
            // The Mac has its Settings window (⌘,) instead.
            .sheet(isPresented: $showingSettings) { SettingsView(model: model) }
            #endif
            .sheet(isPresented: $showingLog) {
                LogView(log: model.log) {
                    LogEntry.draft(night: forecast.shownNight, place: forecast.selectedPlace, now: .now)
                }
                .environment(model.settings)
            }
            #if os(iOS)
            .fullScreenCover(isPresented: showsLocationNotice) { locationNotice }
            #else
            .sheet(isPresented: showsLocationNotice) { locationNotice }
            #endif
            .task {
                if location.authorization == .notDetermined {
                    location.requestWhenInUse()
                } else {
                    model.checkLocationAccess()
                }
            }
            .onChange(of: location.authorization) { old, _ in
                model.checkLocationAccess(justAnswered: old == .notDetermined)
            }
            .onAppear { forecast.pushesNights = !usesSplitView }
            .onChange(of: usesSplitView) { _, split in forecast.pushesNights = !split }
            .onOpenURL { url in
                guard let link = NightLink(url: url) else { return }
                Task { await model.open(link) }
            }
            .onChange(of: location.isAuthorized) { _, isAuthorized in
                if isAuthorized { Task { await model.refresh() } }
            }
    }

    /// The first night listed, or nil before a forecast loads.
    private var currentNight: NightForecast? {
        guard case let .loaded(nights, _, _) = forecast.state else { return nil }
        return nights.first
    }

    /// What a listed night is called: "Tonight" or "This Morning" for the first, its date for the others.
    /// - Parameters:
    ///   - night: The night.
    ///   - nights: The nights listed.
    /// - Returns: The label.
    private func label(for night: NightForecast, in nights: [NightForecast]) -> NightLabel {
        guard night.id == nights.first?.id else { return .date }
        return .current(night.window, at: max(clock, .now))
    }

    /// Whether the refused-location screen is up. Read-only: only its Continue button closes it.
    private var showsLocationNotice: Binding<Bool> {
        Binding(get: { model.isShowingLocationNotice }, set: { _ in })
    }

    /// The refused-location screen.
    private var locationNotice: some View {
        LocationNoticeView(addsDefaultPlace: !model.hasPlaces) { model.continueWithoutLocation() }
    }

    /// The split view or the navigation stack, by width.
    @ViewBuilder private var navigation: some View {
        if usesSplitView {
            NavigationSplitView {
                nights
                    #if os(macOS)
                    // Wide enough for tonight's card without wrapping its score lines.
                    .navigationSplitViewColumnWidth(min: 320, ideal: 360, max: 480)
                    #endif
            } detail: {
                selectedNightDetail
            }
            #if os(macOS)
            .toolbar { macToolbar }
            #endif
        } else {
            NavigationStack(path: pushedNights) {
                nights
                    .navigationDestination(for: NightForecast.ID.self) { id in
                        if case let .loaded(nights, _, _) = forecast.state, let night = nights.first(where: { $0.id == id }) {
                            NightDetailView(night: night, label: label(for: night, in: nights), coordinate: forecast.selectedPlace?.coordinate)
                                #if os(iOS)
                                .toolbar {
                                    if let place = forecast.selectedPlace {
                                        ToolbarItem(placement: .topBarTrailing) {
                                            ShareNightButton(
                                                night: night, label: label(for: night, in: nights), placeName: place.name
                                            )
                                        }
                                    }
                                }
                                #endif
                        } else {
                            // The night is gone (or not loaded): pop back to the list.
                            Color.clear.onAppear { forecast.pushedNightID = nil }
                        }
                    }
            }
        }
    }

    /// The nights list with the place menu, settings and current location buttons: the whole screen
    /// on iPhone, the sidebar on iPad.
    private var nights: some View {
        content
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            // The sidebar's own style draws rows flat; keep the iPhone's grouped cards, tonight's included.
            .listStyle(.insetGrouped)
            .toolbar {
                if !usesSplitView {
                    ToolbarItem(placement: .topBarLeading) { settingsButton }
                    ToolbarItem(placement: .topBarLeading) { logButton }
                    ToolbarItem(placement: .principal) { placeMenu }
                    ToolbarItem(placement: .topBarTrailing) { currentLocationButton }
                    ToolbarItem(placement: .topBarTrailing) { shareButton }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if usesSplitView { sidebarHeader }
            }
            #else
            .listStyle(.inset)
            #endif
    }

    #if os(macOS)
    /// The Mac's window toolbar: the place menu leading, then current location and refresh.
    /// Settings is in the app menu (⌘,).
    @ToolbarContentBuilder private var macToolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) { placeMenu }
        ToolbarItemGroup(placement: .primaryAction) {
            currentLocationButton
            refreshButton
            logButton
            shareButton
        }
    }
    #else
    /// The sidebar's place menu and buttons. In landscape the sidebar's navigation bar shares its row
    /// with the status bar and has room for only one item beside the sidebar button, so they sit
    /// in a row of their own above the nights.
    private var sidebarHeader: some View {
        // Five buttons leave the place name little room in portrait: it truncates rather than wrap.
        HStack(spacing: 16) {
            placeMenu.tint(.primary).layoutPriority(1)
            Spacer(minLength: 4)
            settingsButton
            logButton
            currentLocationButton
            refreshButton
            shareButton
        }
        .labelStyle(.iconOnly)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }
    #endif

    /// Opens the observing log, ⌘L with a keyboard.
    private var logButton: some View {
        Button {
            showingLog = true
        } label: {
            Label {
                Text("Observing log", comment: "Title of the observing log")
            } icon: {
                Image(systemName: "book")
            }
        }
        .keyboardShortcut("l")
    }

    /// Shares the night on screen: the selected one in the split view (iPad, Mac), tonight in the iPhone's list.
    @ViewBuilder private var shareButton: some View {
        if case let .loaded(nights, _, _) = forecast.state, let place = forecast.selectedPlace,
           let night = usesSplitView ? forecast.shownNight : nights.first {
            ShareNightButton(night: night, label: label(for: night, in: nights), placeName: place.name)
        }
    }

    /// iPad and Mac, where pull to refresh is awkward with a pointer (and does nothing on the Mac):
    /// the same forced reload, ⌘R. On the Mac, View > Refresh holds the shortcut.
    private var refreshButton: some View {
        Button {
            Task { await model.refreshNow() }
        } label: {
            Label {
                Text("Refresh", comment: "Button: reload the forecast")
            } icon: {
                Image(systemName: "arrow.clockwise")
            }
        }
        #if os(iOS)
        .keyboardShortcut("r")
        #endif
    }

    /// The split view's detail column.
    @ViewBuilder private var selectedNightDetail: some View {
        if case let .loaded(nights, _, _) = forecast.state {
            if let night = forecast.shownNight {
                NightDetailView(night: night, label: label(for: night, in: nights), coordinate: forecast.selectedPlace?.coordinate)
                    .id(night.id)  // a fresh grid, popover state included, for each night
            } else {
                NoHoursCaption()
            }
        }
    }

    /// The sidebar's selection: the night shown in the detail column.
    private var nightSelection: Binding<NightForecast.ID?> {
        Binding(
            get: { forecast.shownNight?.id },
            set: { forecast.selectedNightID = $0 }
        )
    }

    /// The iPhone's navigation path: at most the one night pushed, kept in the view model so a link can push it.
    private var pushedNights: Binding<[NightForecast.ID]> {
        Binding(
            get: { forecast.pushedNightID.map { [$0] } ?? [] },
            set: { forecast.pushedNightID = $0.last }
        )
    }

    /// A night in the list: a selectable row in the sidebar, or a link that pushes its detail.
    /// - Parameters:
    ///   - night: The night.
    ///   - label: The row's content.
    /// - Returns: The row or link.
    @ViewBuilder private func nightLink(
        _ night: NightForecast, @ViewBuilder label: () -> some View
    ) -> some View {
        if usesSplitView {
            label().tag(night.id)
        } else {
            NavigationLink(value: night.id) {
                label()
            }
        }
    }

    /// The nights, or the loading, no-place or error state.
    @ViewBuilder private var content: some View {
        switch forecast.state {
        case .loading:
            loadingView
        // No place yet, but one is on its way: don't ask for one. The same once it is there and about to load.
        case .noPlace where model.isSettlingLocation || model.hasPlaces:
            loadingView
        case .noPlace:
            noPlaceView
        case .failed(let error):
            ContentUnavailableView {
                Label {
                    Text("Couldn’t load the forecast", comment: "Title when the forecast failed to load")
                } icon: {
                    Image(systemName: "icloud.slash")
                }
            } description: {
                Text(Self.message(for: error))
            } actions: {
                Button {
                    Task { await forecast.load() }
                } label: {
                    Text("Retry", comment: "Button: try loading the forecast again")
                }
                .buttonStyle(.borderedProminent)
            }
        case let .loaded(nights, fetchedAt, isStale):
            nightList(nights, fetchedAt: fetchedAt, isStale: isStale)
        }
    }

    /// Shown while the forecast loads.
    private var loadingView: some View {
        ProgressView { Text("Loading forecast…", comment: "Shown while the forecast loads") }
    }

    /// The list of nights: tonight's card first, then the later nights, and the data's age.
    /// - Parameters:
    ///   - nights: The nights.
    ///   - fetchedAt: When the forecast was fetched.
    ///   - isStale: Whether it is a cached forecast served after a failed fetch.
    /// - Returns: The list.
    private func nightList(_ nights: [NightForecast], fetchedAt: Date, isStale: Bool) -> some View {
        List(selection: usesSplitView ? nightSelection : nil) {
            if model.autoBortle?.failureNotice == true {
                Section {
                    HStack {
                        Label {
                            Text(
                                "The sky brightness for this place couldn’t be downloaded, so the deep-sky score isn’t adjusted for light pollution.",
                                comment: "Banner when the light pollution lookup fails"
                            )
                        } icon: {
                            Image(systemName: "moon.stars")
                        }
                        Spacer()
                        Button {
                            model.autoBortle?.dismissNotice()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Dismiss", comment: "Button: hide a banner"))
                    }
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                }
            }
            if isStale {
                Section {
                    Label {
                        Text(
                            "Offline — showing forecast from \(fetchedAt.formatted(.relative(presentation: .named)))",
                            comment: "Banner when offline; the argument is a relative time like '2 hours ago'"
                        )
                    } icon: {
                        Image(systemName: "wifi.slash")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                }
            }
            if let tonight = nights.first {
                Section {
                    nightLink(tonight) {
                        NightCard(night: tonight, label: label(for: tonight, in: nights)).hoverHighlight()
                    }
                    .disabled(tonight.hours.isEmpty)
                } footer: {
                    TimeZoneNote(placeTimeZone: tonight.window.timeZone)
                }
            }
            if nights.count > 1 {
                Section {
                    ForEach(nights.dropFirst()) { night in
                        nightLink(night) {
                            NightRow(night: night).hoverHighlight()
                        }
                        .disabled(night.hours.isEmpty)
                    }
                } header: {
                    Text("Next nights", comment: "Header above the list of the following nights")
                }
            }
        }
        .refreshable { await model.refreshNow() }
    }

    /// Shown with no place: asks for location access or a place to be added.
    private var noPlaceView: some View {
        ContentUnavailableView {
            Label {
                Text("Add a place or allow location", comment: "Title when there is no place to forecast")
            } icon: {
                Image(systemName: "location.slash")
            }
        } description: {
            if location.authorization == .denied || location.authorization == .restricted {
                Text("Location access is off. You can turn it on in Settings.", comment: "Shown when location permission was denied")
            }
        } actions: {
            Button(action: requestLocation) {
                Text("Allow location", comment: "Button: ask for location permission")
            }
            .buttonStyle(.borderedProminent)
            Button {
                model.requestNewPlace()
            } label: {
                Text("Add a place", comment: "Button: add a saved place")
            }
        }
    }

    /// The place picker, with Add a place and Edit places.
    private var placeMenu: some View {
        Menu {
            Picker(selection: placeSelection) {
                ForEach(allPlaces) { place in
                    Label(place.name, systemImage: place.isCurrentLocation ? "location.fill" : "mappin")
                        .tag(Optional(place.id))
                }
            } label: {
                Text("Place", comment: "Accessibility label for the place picker")
            }
            Divider()
            Button {
                model.requestNewPlace()
            } label: {
                Label {
                    Text("Add a place", comment: "Button: add a saved place")
                } icon: {
                    Image(systemName: "plus")
                }
            }
            Button {
                model.isShowingPlaces = true
            } label: {
                Label {
                    Text("Manage places…", comment: "Button: open the places list")
                } icon: {
                    Image(systemName: "list.bullet")
                }
            }
        } label: {
            #if os(iOS)
            HStack(spacing: 4) {
                placeMenuTitle.lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
            }
            .font(.headline)
            .foregroundStyle(.primary)
            #else
            // A toolbar pull-down draws its own indicator.
            placeMenuTitle
            #endif
        }
        #if os(macOS)
        .fixedSize()
        #endif
    }

    /// The place menu's title: the place's name with a location symbol.
    @ViewBuilder private var placeMenuTitle: some View {
        if let place = forecast.selectedPlace {
            Text(verbatim: place.name)
        } else {
            Text("No place", comment: "Place menu title when there is no place")
        }
    }

    #if os(iOS)
    /// The Settings button (iOS).
    private var settingsButton: some View {
        Button {
            showingSettings = true
        } label: {
            Label {
                Text("Settings", comment: "Button: open settings")
            } icon: {
                Image(systemName: "gearshape")
            }
        }
        // ⌘, as on the Mac (whose Settings window has it already).
        .keyboardShortcut(",")
    }
    #endif

    /// The 📍 button: jump to the current location.
    private var currentLocationButton: some View {
        Button {
            if location.isAuthorized {
                forecast.selectedPlaceID = model.places.current?.id
                Task { await model.refresh() }
            } else {
                requestLocation()
            }
        } label: {
            Label {
                Text("Current location", comment: "Button: forecast for the current location")
            } icon: {
                Image(systemName: forecast.selectedPlace?.isCurrentLocation == true ? "location.fill" : "location")
            }
        }
    }

    /// The current location, then the saved places.
    private var allPlaces: [Place] {
        [model.places.current].compactMap { $0 } + model.places.saved
    }

    /// The selected place; choosing one loads its forecast.
    private var placeSelection: Binding<UUID?> {
        Binding(
            get: { forecast.selectedPlace?.id },
            set: { id in
                forecast.selectedPlaceID = id
                Task { await forecast.load() }
            }
        )
    }

    /// Asks for location access, or opens system settings when it was refused.
    private func requestLocation() {
        switch location.authorization {
        case .notDetermined:
            location.requestWhenInUse()
        default:
            openURL(SystemSettingsLink.locationServices)
        }
    }

    /// - Parameter error: The fetch error.
    /// - Returns: The message shown.
    private static func message(for error: OpenMeteoError) -> LocalizedStringResource {
        switch error {
        case .offlineNoCache:
            LocalizedStringResource("You’re offline and there’s no saved forecast for this place yet.", comment: "Forecast error")
        case .http(let status):
            LocalizedStringResource("The forecast service returned an error (\(status)). Try again later.", comment: "Forecast error with HTTP status")
        case .decoding:
            LocalizedStringResource("The forecast data couldn’t be read. Try again later.", comment: "Forecast error")
        }
    }
}

/// A night's card: its title, darkness and Moon, and both scores in full. Tonight's on the main screen; any
/// night's in a shared image.
struct NightCard: View {
    /// The night shown.
    let night: NightForecast
    /// What the night is called.
    let label: NightLabel
    /// The display settings.
    @Environment(AppSettings.self) private var settings

    /// The zone times are shown in.
    private var timeZone: TimeZone { settings.displayTimeZone(for: night.window.timeZone) }

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: Formatters.nightTitle(night.window, label: label))
                    .font(.title3.weight(.bold))
                Spacer()
                if night.isLowConfidence { LowConfidenceCaption() }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: DarknessText.text(night.window, label: label, timeZone: timeZone))
                if let moon = MoonText.tonight(night.moon, dark: night.window.darkInterval, timeZone: timeZone) {
                    Text(verbatim: moon)
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            if night.hours.isEmpty {
                NoHoursCaption()
            } else {
                ScoreLine(kind: .planetary, score: night.planetary, confidence: night.seeingConfidence,
                          style: .full, timeZone: timeZone)
                ScoreLine(kind: .deepSky, score: night.deepSky, confidence: night.confidence,
                          style: .full, timeZone: timeZone)
            }
        }
        .padding(.vertical, 6)
    }
}

/// How dark the night gets, e.g. "Dark 18:02–05:41", with times in `timeZone` (the display zone).
enum DarknessText {
    /// - Parameters:
    ///   - window: The night.
    ///   - label: What the night is called.
    ///   - timeZone: The zone times are shown in.
    /// - Returns: The text.
    static func text(_ window: NightWindow, label: NightLabel, timeZone: TimeZone) -> String {
        guard let interval = window.darkInterval, window.darkness != .none else {
            // After midnight the plain wording: "tonight" would read as the coming evening.
            return label == .tonight
                ? String(localized: "No darkness tonight", comment: "Tonight the sky never gets darker than civil twilight")
                : String(localized: "No darkness", comment: "On this night the sky never gets darker than civil twilight")
        }
        let times = Formatters.interval(interval, in: timeZone)
        switch window.darkness {
        case .astronomical:
            return String(localized: "Dark \(times)", comment: "Astronomical darkness interval")
        case .nautical, .none:
            return String(localized: "No full darkness · nautical twilight \(times)", comment: "Only nautical darkness; interval")
        }
    }
}

/// The Mac's pointer feedback on night rows: a faint fill while the pointer is over the row.
private struct HoverHighlight: ViewModifier {
    /// Whether the pointer is over the row.
    @State private var isHovered = false

    /// The row with its hover fill on the Mac; unchanged elsewhere.
    /// - Parameter content: The row.
    /// - Returns: The row with the effect.
    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .background {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.primary.opacity(isHovered ? 0.08 : 0))
                    .padding(.horizontal, -6)
            }
            .onHover { isHovered = $0 }
        #else
        content
        #endif
    }
}

/// Hover feedback.
private extension View {
    /// - Returns: The view with the Mac's hover highlight.
    func hoverHighlight() -> some View { modifier(HoverHighlight()) }
}
