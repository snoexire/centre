import SwiftUI
import CoreLocation

struct ExpensePlacePicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var state: ExpensePlacePickerState
    @ObservedObject private var locationProvider: CurrentLocationProvider
    // Set when the user taps Nearby, so one capture log entry is written per request.
    @State private var logsNextNearbyResult = false

    private let onSelect: (ExpensePlaceSelection) -> Void
    private let onEnterDetails: () -> Void

    init(
        selection: ExpensePlaceSelection,
        locationProvider: CurrentLocationProvider,
        onSelect: @escaping (ExpensePlaceSelection) -> Void,
        onEnterDetails: @escaping () -> Void
    ) {
        _state = State(initialValue: ExpensePlacePickerState(selection: selection))
        self.locationProvider = locationProvider
        self.onSelect = onSelect
        self.onEnterDetails = onEnterDetails
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Search CUHK places or enter a place", text: $state.query)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Search CUHK places or enter a place")

                    if let customPlace = state.customPlace {
                        Button("Use ‘\(customPlace)’") {
                            if state.useCustomPlace() {
                                commit(state.selection)
                            }
                        }
                    }
                } footer: {
                    Text("Choose where the purchase happened, even if you are somewhere else now.")
                }

                if state.customPlace != nil {
                    Section("Search results") {
                        let results = state.searchResults
                        ForEach(results) { venue in
                            CampusVenueButton(venue: venue, onSelect: selectVenue)
                        }
                        if results.isEmpty {
                            Text("No catalog matches. You can use your entered place.")
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    if !state.visibleNearbyGroups.isEmpty {
                        CampusAreaSection(
                            title: "Nearby suggestions",
                            groups: state.visibleNearbyGroups,
                            onSelect: selectVenue,
                            onEnterDetails: enterDetails,
                            onCancel: { dismiss() }
                        )
                        if state.nearbyGroups.count > 1 {
                            Button(state.showsMoreNearby ? "Show fewer suggestions" : "Show more CUHK suggestions") {
                                state.showsMoreNearby.toggle()
                            }
                        }
                    }

                    CampusAreaSection(
                        title: "Choose a CUHK place",
                        groups: state.campusGroups,
                        onSelect: selectVenue,
                        onEnterDetails: enterDetails,
                        onCancel: { dismiss() }
                    )
                }

                if let selectedPlace = state.selection.place {
                    Section("Selected place") {
                        Text(selectedPlace)
                        Button("Clear place", role: .destructive) {
                            var cleared = state.selection
                            cleared.clear()
                            commit(cleared)
                        }
                    }
                }

                NearbyCampusActionSection(
                    isRequesting: locationProvider.isRequesting,
                    message: state.nearbyMessage
                ) {
                    state.requestNearby()
                    logsNextNearbyResult = true
                    locationProvider.requestLocation()
                    refreshNearby()
                }

                PlacePickerExitSection(onEnterDetails: enterDetails, onCancel: { dismiss() })
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Where did you pay?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                // Reuse a fix already requested in this editor, without requesting another.
                if locationProvider.location != nil {
                    state.requestNearby()
                    refreshNearby()
                }
            }
            .onChange(of: locationProvider.status) {
                refreshNearby()
            }
        }
    }

    private func selectVenue(_ venue: CentrePlace) {
        var selected = state.selection
        selected.selectVenue(id: venue.id)
        commit(selected)
    }

    private func commit(_ selection: ExpensePlaceSelection) {
        onSelect(selection)
        dismiss()
    }

    private func enterDetails() {
        onEnterDetails()
        dismiss()
    }

    private func refreshNearby() {
        guard !locationProvider.isRequesting else { return }
        let location = locationProvider.location
        state.receiveNearby(
            latitude: location?.coordinate.latitude,
            longitude: location?.coordinate.longitude,
            accuracy: location?.horizontalAccuracy
        )
        logNearbyResult(location)
    }

    private func logNearbyResult(_ location: CLLocation?) {
        // Wait for the permission prompt to resolve before logging a result.
        let authorization = CaptureLogEntry.Authorization.current()
        guard logsNextNearbyResult,
              CaptureLogFeature.isEnabled,
              authorization.status != .notDetermined else {
            return
        }
        logsNextNearbyResult = false
        CaptureLogRecorder.log(
            CaptureLogRecorder.locationSampleEntry(
                source: .manual,
                context: "Nearby on campus in the place picker",
                location: location,
                locationStatus: locationProvider.status,
                outcomeDetail: "Suggestions shown only; nothing saved.",
                authorization: authorization
            )
        )
    }
}

private struct CampusAreaSection: View {
    let title: LocalizedStringKey
    let groups: [CentrePlaceGroup]
    let onSelect: (CentrePlace) -> Void
    let onEnterDetails: () -> Void
    let onCancel: () -> Void

    var body: some View {
        Section {
            ForEach(groups) { group in
                NavigationLink {
                    CampusVenueList(
                        group: group,
                        onSelect: onSelect,
                        onEnterDetails: onEnterDetails,
                        onCancel: onCancel
                    )
                } label: {
                    Text(group.manualSelectionTitle)
                        .multilineTextAlignment(.leading)
                }
            }
        } header: {
            Text(title)
        }
    }
}

private struct CampusVenueList: View {
    let group: CentrePlaceGroup
    let onSelect: (CentrePlace) -> Void
    let onEnterDetails: () -> Void
    let onCancel: () -> Void

    var body: some View {
        List {
            Section {
                ForEach(CentrePlaceCatalog.places(in: group)) { venue in
                    CampusVenueButton(venue: venue, onSelect: onSelect)
                }
            } footer: {
                Text("Choose a listed venue. Opening an area does not select a place.")
            }
            PlacePickerExitSection(onEnterDetails: onEnterDetails, onCancel: onCancel)
        }
        .navigationTitle(group.manualSelectionTitle)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CampusVenueButton: View {
    let venue: CentrePlace
    let onSelect: (CentrePlace) -> Void

    var body: some View {
        Button {
            onSelect(venue)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(venue.manualSelectionName)
                Text(venue.services.map(\.rawValue).formatted(.list(type: .and)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
        }
    }
}

private struct NearbyCampusActionSection: View {
    let isRequesting: Bool
    let message: LocalizedStringResource?
    let requestNearby: () -> Void

    var body: some View {
        Section {
            Button(action: requestNearby) {
                HStack {
                    Label("Nearby on campus", systemImage: "location")
                    Spacer()
                    if isRequesting {
                        ProgressView()
                    }
                }
            }
            .disabled(isRequesting)
            if let message, !isRequesting {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } footer: {
            Text("Current location only suggests areas. Choose the venue where the purchase happened.")
        }
    }
}

private struct PlacePickerExitSection: View {
    let onEnterDetails: () -> Void
    let onCancel: () -> Void

    var body: some View {
        Section {
            Button("Somewhere else / Enter details", action: onEnterDetails)
            Button("Cancel", role: .cancel, action: onCancel)
        }
    }
}
