import SwiftUI
import MapKit
import CoreLocation
import UIKit

// Beta diagnostics: what Centre captured for each payment or location sample.
struct CaptureLogView: View {
    @State private var store = CaptureLogStore.shared
    @StateObject private var tester = CentreLocationTester()
    @State private var logsNextTestResult = false
    @State private var showingClearConfirmation = false

    var body: some View {
        List {
            Section {
                Button {
                    logsNextTestResult = true
                    tester.requestLocation()
                    logTestCaptureIfFinished()
                } label: {
                    HStack {
                        Label("Log test capture here", systemImage: "location.viewfinder")
                        Spacer()
                        if tester.isRequesting {
                            ProgressView()
                        }
                    }
                }
                .disabled(tester.isRequesting)
            } footer: {
                Text("Requests your current location and records what Centre would match. No expense is saved.")
            }

            if let error = store.lastError {
                Section {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }

            Section("Last \(CaptureLogStore.maximumEntries) entries, newest first") {
                if store.entries.isEmpty {
                    Text("No captures logged yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.entries) { entry in
                    NavigationLink {
                        CaptureLogDetailView(entry: entry)
                    } label: {
                        CaptureLogRow(entry: entry)
                    }
                }
            }
        }
        .navigationTitle("Capture Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Clear log", role: .destructive) {
                    showingClearConfirmation = true
                }
                .disabled(store.entries.isEmpty)
            }
        }
        .confirmationDialog(
            "Clear the capture log?",
            isPresented: $showingClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear log", role: .destructive) {
                store.clear()
            }
        } message: {
            Text("This removes only diagnostic entries. Expenses are not affected.")
        }
        .onChange(of: tester.status) {
            logTestCaptureIfFinished()
        }
        .tint(.indigo)
    }

    private func logTestCaptureIfFinished() {
        let authorization = CaptureLogEntry.Authorization.current()
        guard logsNextTestResult,
              !tester.isRequesting,
              authorization.status != .notDetermined else {
            return
        }
        logsNextTestResult = false
        CaptureLogRecorder.log(
            CaptureLogRecorder.locationSampleEntry(
                source: .testCapture,
                context: "Log test capture button",
                location: tester.location,
                locationStatus: tester.status,
                outcomeDetail: "Test capture only; nothing saved.",
                authorization: authorization
            )
        )
    }
}

private struct CaptureLogRow: View {
    let entry: CaptureLogEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(entry.source.title)
                    .font(.headline)
                Spacer()
                Text(entry.outcome.title)
                    .font(.caption)
                    .foregroundStyle(entry.outcome == .error ? .red : .secondary)
            }
            Text(entry.formattedTimestamp(entry.timestamp))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Place: \(entry.placeDecision.reason.title) · Location: \(entry.locationOrigin.title)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct CaptureLogDetailView: View {
    let entry: CaptureLogEntry
    @State private var copied = false

    var body: some View {
        List {
            Section {
                Button {
                    UIPasteboard.general.string = entry.plainText
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy details", systemImage: "doc.on.doc")
                }
            }

            Section("Capture") {
                LabeledContent("Timestamp", value: entry.formattedTimestamp(entry.timestamp))
                LabeledContent("Time zone", value: entry.timeZoneIdentifier)
                LabeledContent("Kind", value: entry.kind == .payment ? "Payment event" : "Location sample")
                LabeledContent("Source", value: entry.source.title)
            }

            Section("Raw input") {
                if entry.rawInput.isEmpty {
                    Text("None")
                }
                ForEach(Array(entry.rawInput.enumerated()), id: \.offset) { _, field in
                    LabeledContent(field.name) {
                        Text(field.value.isEmpty ? "(empty)" : field.value)
                            .textSelection(.enabled)
                    }
                }
            }

            Section("Location at capture") {
                if let location = entry.location {
                    CaptureLogMap(entry: entry, location: location)
                        .listRowInsets(EdgeInsets())
                }
                LabeledContent("Origin", value: entry.locationOrigin.title)
                if let location = entry.location {
                    LabeledContent("Latitude", value: String(format: "%.6f", location.latitude))
                    LabeledContent("Longitude", value: String(format: "%.6f", location.longitude))
                    LabeledContent("Accuracy", value: String(format: "±%.1f m", location.horizontalAccuracy))
                    LabeledContent("Fix taken", value: entry.formattedTimestamp(location.fixTimestamp))
                    if let age = entry.locationAge {
                        LabeledContent("Fix age", value: String(format: "%.1f s", age))
                    }
                }
                if let note = entry.locationNote {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Permission", value: entry.authorization.title)
            }

            Section("Place matching") {
                LabeledContent("Reason", value: entry.placeDecision.reason.title)
                LabeledContent("Chosen", value: entry.placeDecision.chosenSummary)
                if let detail = entry.placeDecision.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(entry.placeDecision.candidates, id: \.placeID) { candidate in
                    VStack(alignment: .leading) {
                        Text("\(candidate.name) [\(candidate.placeID)]")
                        Text(
                            String(
                                format: "%.1f m away · radius %.0f m%@",
                                candidate.distance,
                                candidate.radius,
                                candidate.isWithinRadius ? " · within radius + accuracy" : ""
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }

            Section("What Centre did") {
                LabeledContent("Result", value: entry.outcome.title)
                Text(entry.outcomeDetail)
                    .textSelection(.enabled)
            }
        }
        .navigationTitle(entry.source.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CaptureLogMap: View {
    let entry: CaptureLogEntry
    let location: CaptureLogEntry.Location

    private var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
    }

    var body: some View {
        Map(
            initialPosition: .region(
                MKCoordinateRegion(
                    center: coordinate,
                    latitudinalMeters: 500,
                    longitudinalMeters: 500
                )
            )
        ) {
            ForEach(entry.placeDecision.candidates, id: \.placeID) { candidate in
                let center = CLLocationCoordinate2D(
                    latitude: candidate.latitude,
                    longitude: candidate.longitude
                )
                MapCircle(center: center, radius: candidate.radius)
                    .foregroundStyle(
                        (candidate.placeID == entry.placeDecision.chosenPlaceID ? Color.green : Color.orange)
                            .opacity(0.2)
                    )
                    .stroke(.orange, lineWidth: 1)
                Marker(candidate.name, coordinate: center)
                    .tint(candidate.placeID == entry.placeDecision.chosenPlaceID ? .green : .orange)
            }

            if location.horizontalAccuracy > 0 {
                MapCircle(center: coordinate, radius: location.horizontalAccuracy)
                    .foregroundStyle(.indigo.opacity(0.15))
                    .stroke(.indigo, lineWidth: 1)
            }

            Annotation("Captured point", coordinate: coordinate) {
                Image(systemName: "location.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.indigo)
                    .background(.background, in: Circle())
            }
        }
        .frame(height: 260)
    }
}
