import SwiftUI
import SwiftData
import CoreLocation

#if DEBUG
// Builds a fake Wallet notification and sends it through the same import
// path the Shortcut uses (PaymentImportService.record), so the result
// matches what a real payment would do. Each run is added to the Capture Log
// as a "Test capture".
struct PaymentSimulatorView: View {
    @Environment(\.modelContext)
    private var context

    @StateObject
    private var tester = CurrentLocationProvider()

    enum Method: String, CaseIterable, Identifiable {
        case card = "Card"
        case octopusPurchase = "Octopus purchase"
        case octopusTrain = "Octopus train"
        case octopusTrip = "Octopus trip in progress"

        var id: String { rawValue }
    }

    enum LocationMode: String, CaseIterable, Identifiable {
        case place = "Campus place"
        case current = "My current location"
        case custom = "Custom coordinates"
        case none = "No location"

        var id: String { rawValue }
    }

    private struct Preset: Identifiable {
        let name: String
        let method: Method
        var cardLabel = "HSBC"
        var merchant = ""
        let amount: String
        let locationMode: LocationMode
        var placeID = "mc-cafe"
        var coordinate: (Double, Double)? = nil

        var id: String { name }
    }

    private static let presets: [Preset] = [
        Preset(
            name: "Social Corner (HSBC)",
            method: .card,
            merchant: "KPay*SOCIAL CORNER, Ma Liu Shui, Sha Tin, New Territories",
            amount: "21.00",
            locationMode: .place,
            placeID: "mc-cafe"
        ),
        Preset(
            name: "FOTD (HSBC)",
            method: .card,
            merchant: "FOTD",
            amount: "38.00",
            locationMode: .place,
            placeID: "mc-canteen"
        ),
        Preset(
            name: "IVM purchase",
            method: .card,
            merchant: "IVM Technology",
            amount: "15.00",
            locationMode: .place,
            placeID: "mc-vending-1"
        ),
        Preset(
            name: "IVM HK$1 deposit",
            method: .card,
            merchant: "IVM Technology",
            amount: "1.00",
            locationMode: .place,
            placeID: "mc-vending-1"
        ),
        Preset(
            name: "Keeta (online)",
            method: .card,
            merchant: "Keeta",
            amount: "112.90",
            locationMode: .none
        ),
        Preset(
            name: "Unknown shop at SHHO",
            method: .card,
            merchant: "Campus Shop",
            amount: "25.00",
            locationMode: .place,
            placeID: "shho-cafe"
        ),
        Preset(
            name: "Octopus at SHHO Café",
            method: .octopusPurchase,
            amount: "62.00",
            locationMode: .place,
            placeID: "shho-cafe"
        ),
        Preset(
            name: "Octopus outside CUHK",
            method: .octopusPurchase,
            amount: "50.00",
            locationMode: .custom,
            coordinate: (22.31930, 114.16940)
        ),
        Preset(
            name: "Octopus train",
            method: .octopusTrain,
            amount: "12.40",
            locationMode: .none
        )
    ]

    @State private var method: Method = .card
    @State private var cardLabel = "HSBC"
    @State private var merchant = ""
    @State private var amountText = "21.00"

    @State private var usesCurrentTime = true
    @State private var paymentDate = Date()

    @State private var locationMode: LocationMode = .place
    @State private var placeID = "mc-cafe"
    @State private var latitudeText = "22.418767"
    @State private var longitudeText = "114.210316"
    @State private var accuracy: Double = 10

    @State private var results: [String] = []

    // MTR journey test: entry and exit stations, and the trip length.
    // Coordinates are approximate station entrances.
    private struct Station: Identifiable, Hashable {
        let name: String
        let latitude: Double
        let longitude: Double
        var id: String { name }
    }

    private static let stations: [Station] = [
        Station(name: "University", latitude: 22.4134, longitude: 114.2101),
        Station(name: "Sha Tin", latitude: 22.3826, longitude: 114.1873),
        Station(name: "Kowloon Tong", latitude: 22.3370, longitude: 114.1762),
        Station(name: "Mong Kok East", latitude: 22.3221, longitude: 114.1724),
        Station(name: "Hung Hom", latitude: 22.3030, longitude: 114.1817),
        Station(name: "Tsim Sha Tsui", latitude: 22.2972, longitude: 114.1722),
        Station(name: "Admiralty", latitude: 22.2793, longitude: 114.1648),
        Station(name: "Central", latitude: 22.2819, longitude: 114.1580)
    ]

    @State private var fromStation = "University"
    @State private var toStation = "Central"
    @State private var journeyMinutes: Double = 35
    @State private var sendsTripStart = true
    @State private var fareText = "9.20"

    var body: some View {
        Form {
            Section {
                ForEach(Self.presets) { preset in
                    Button(preset.name) {
                        apply(preset)
                    }
                }
            } header: {
                Text("Presets")
            } footer: {
                Text("A preset fills in the form below. Change anything, then tap Simulate payment.")
            }

            Section("Payment") {
                Picker("Method", selection: $method) {
                    ForEach(Method.allCases) { Text($0.rawValue).tag($0) }
                }

                if method == .card {
                    TextField("Card label (notification title)", text: $cardLabel)
                        .textInputAutocapitalization(.never)
                    TextField("Merchant (notification subtitle)", text: $merchant, axis: .vertical)
                        .textInputAutocapitalization(.never)
                }

                if method != .octopusTrip {
                    HStack {
                        Text("HK$")
                        TextField("Amount", text: $amountText)
                            .keyboardType(.decimalPad)
                    }
                }

                Toggle("Use the current time", isOn: $usesCurrentTime)
                if !usesCurrentTime {
                    DatePicker("Date", selection: $paymentDate)
                }
            }

            Section {
                Picker("Location", selection: $locationMode) {
                    ForEach(LocationMode.allCases) { Text($0.rawValue).tag($0) }
                }

                switch locationMode {
                case .place:
                    Picker("Place", selection: $placeID) {
                        ForEach(CentrePlaceCatalog.places) { place in
                            Text(place.manualSelectionName).tag(place.id)
                        }
                    }
                case .current:
                    Button {
                        tester.requestLocation()
                    } label: {
                        HStack {
                            Label("Get current location", systemImage: "location.fill")
                            Spacer()
                            if tester.isRequesting { ProgressView() }
                        }
                    }
                    .disabled(tester.isRequesting)
                    Text(currentLocationSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .custom:
                    TextField("Latitude", text: $latitudeText)
                        .keyboardType(.numbersAndPunctuation)
                    TextField("Longitude", text: $longitudeText)
                        .keyboardType(.numbersAndPunctuation)
                case .none:
                    EmptyView()
                }

                if locationMode == .place || locationMode == .custom {
                    VStack(alignment: .leading) {
                        Text("Accuracy ±\(Int(accuracy)) m")
                        Slider(value: $accuracy, in: 5...200, step: 5)
                    }
                }
            } header: {
                Text("Location sent with the payment")
            } footer: {
                Text("Centre ignores locations less accurate than ±100 m. Real Shortcut locations are often exactly ±100 m.")
            }

            Section {
                Picker("From", selection: $fromStation) {
                    ForEach(Self.stations) { Text($0.name).tag($0.name) }
                }
                Picker("To", selection: $toStation) {
                    ForEach(Self.stations) { Text($0.name).tag($0.name) }
                }
                HStack {
                    Text("HK$")
                    TextField("Fare", text: $fareText)
                        .keyboardType(.decimalPad)
                }
                VStack(alignment: .leading) {
                    Text("Journey \(Int(journeyMinutes)) min")
                    Slider(value: $journeyMinutes, in: 5...240, step: 5)
                }
                Toggle("Send Trip in Progress at entry", isOn: $sendsTripStart)
                Button {
                    simulateJourney()
                } label: {
                    Label("Simulate MTR journey", systemImage: "tram.fill")
                        .font(.headline)
                }
            } header: {
                Text("MTR journey")
            } footer: {
                Text(
                    "Sends Trip in Progress at the entry station, then the fare at the exit "
                    + "station, ending now. Journeys over "
                    + "3 hours, or with Trip in Progress off, should show only To."
                )
            }

            Section {
                Button {
                    simulate()
                } label: {
                    Label("Simulate payment", systemImage: "play.circle.fill")
                        .font(.headline)
                }
            } footer: {
                Text(
                    "Saves through the real import path, so it can create real transactions "
                    + "and card setup prompts. Running the same payment twice with a fixed date "
                    + "tests duplicate detection."
                )
            }

            if !results.isEmpty {
                Section("Results (newest first)") {
                    ForEach(Array(results.enumerated()), id: \.offset) { _, result in
                        Text(result)
                            .font(.callout)
                    }
                    Button("Clear results", role: .destructive) {
                        results.removeAll()
                    }
                }
            }
        }
        .navigationTitle("Payment Simulator")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Form helpers

    private var currentLocationSummary: String {
        guard let location = tester.location else { return tester.status }
        return String(
            format: "%.6f, %.6f · ±%.0f m",
            location.coordinate.latitude,
            location.coordinate.longitude,
            location.horizontalAccuracy
        )
    }

    private var amountInCents: Int? {
        cents(from: amountText)
    }

    private func cents(from text: String) -> Int? {
        let cleaned = text
            .replacingOccurrences(of: "HK$", with: "")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let value = Double(cleaned), value > 0, value < 1_000_000 else {
            return nil
        }
        return Int((value * 100).rounded())
    }

    private func apply(_ preset: Preset) {
        method = preset.method
        cardLabel = preset.cardLabel
        merchant = preset.merchant
        amountText = preset.amount
        locationMode = preset.locationMode
        placeID = preset.placeID
        if let coordinate = preset.coordinate {
            latitudeText = String(coordinate.0)
            longitudeText = String(coordinate.1)
        }
        usesCurrentTime = true
    }

    // The location this run sends, or nil for none.
    private func simulatedLocation(at date: Date) -> Result<CLLocation?, SimulatorError> {
        let coordinate: CLLocationCoordinate2D
        switch locationMode {
        case .none:
            return .success(nil)
        case .current:
            guard let location = tester.location else {
                return .failure(.noCurrentLocation)
            }
            return .success(location)
        case .place:
            guard let place = CentrePlaceCatalog.place(withID: placeID) else {
                return .failure(.invalidLocation)
            }
            coordinate = place.coordinate
        case .custom:
            guard let latitude = Double(latitudeText),
                  let longitude = Double(longitudeText),
                  (-90...90).contains(latitude),
                  (-180...180).contains(longitude) else {
                return .failure(.invalidLocation)
            }
            coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
        return .success(
            CLLocation(
                coordinate: coordinate,
                altitude: 0,
                horizontalAccuracy: accuracy,
                verticalAccuracy: -1,
                timestamp: date
            )
        )
    }

    private enum SimulatorError: Error {
        case noCurrentLocation
        case invalidLocation

        var message: String {
            switch self {
            case .noCurrentLocation: "Tap Get current location first."
            case .invalidLocation: "Enter a valid latitude and longitude."
            }
        }
    }

    // Title, subtitle and body in the shapes the parsers expect.
    private func notification(amount: String) -> (title: String, subtitle: String, body: String) {
        let balance = "Your new balance is HK$100.00."
        switch method {
        case .card:
            return (cardLabel, merchant, "HK$\(amount)")
        case .octopusPurchase:
            return ("Octopus", "HK$\(amount) Purchase", balance)
        case .octopusTrain:
            return ("Octopus", "HK$\(amount) for Train", balance)
        case .octopusTrip:
            return ("Octopus", "Trip in Progress", "")
        }
    }

    // MARK: - Run

    private func simulate() {
        let cents: Int
        if method == .octopusTrip {
            cents = 0
        } else {
            guard let parsed = amountInCents else {
                results.insert("Enter an amount, for example 21.00.", at: 0)
                return
            }
            cents = parsed
        }

        if method == .card,
           cardLabel.trimmingCharacters(in: .whitespaces).isEmpty
            || merchant.trimmingCharacters(in: .whitespaces).isEmpty {
            results.insert("Enter a card label and a merchant.", at: 0)
            return
        }

        let date = usesCurrentTime ? Date() : paymentDate
        let location: CLLocation?
        switch simulatedLocation(at: Date()) {
        case .success(let value):
            location = value
        case .failure(let error):
            results.insert(error.message, at: 0)
            return
        }

        let amount = String(format: "%d.%02d", cents / 100, cents % 100)
        let input = notification(amount: amount)
        let summary = method == .card
            ? "\(merchant) · HK$\(amount)"
            : "\(method.rawValue) · HK$\(amount)"
        send(input, date: date, location: location, summary: summary)
    }

    private func simulateJourney() {
        guard let cents = cents(from: fareText) else {
            results.insert("Enter a fare, for example 9.20.", at: 0)
            return
        }
        guard let from = Self.stations.first(where: { $0.name == fromStation }),
              let to = Self.stations.first(where: { $0.name == toStation }) else {
            return
        }
        let fareDate = Date()
        let entryDate = fareDate.addingTimeInterval(-journeyMinutes * 60)
        let amount = String(format: "%d.%02d", cents / 100, cents % 100)
        let balance = "Your new balance is HK$100.00."

        if sendsTripStart {
            send(
                ("Octopus", "Trip in Progress", ""),
                date: entryDate,
                location: stationLocation(from, at: entryDate),
                summary: "MTR entry · \(from.name)"
            )
        }
        send(
            ("Octopus", "HK$\(amount) for Train", balance),
            date: fareDate,
            location: stationLocation(to, at: fareDate),
            summary: "MTR fare · \(to.name) · HK$\(amount)"
        )
    }

    private func stationLocation(_ station: Station, at date: Date) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(
                latitude: station.latitude,
                longitude: station.longitude
            ),
            altitude: 0,
            horizontalAccuracy: accuracy,
            verticalAccuracy: -1,
            timestamp: date
        )
    }

    // Records one notification through the real import path and
    // adds the outcome to the results and the Capture Log.
    private func send(
        _ input: (title: String, subtitle: String, body: String),
        date: Date,
        location: CLLocation?,
        summary: String
    ) {
        CaptureLogRecorder.discoveryNotificationRequested = false
        var message: String?
        var failure: (any Error)?

        do {
            // A separate context, like the Shortcut, so the app's main
            // context keeps its own autosave setting.
            message = try PaymentImportService.record(
                title: input.title,
                subtitle: input.subtitle,
                body: input.body,
                date: date,
                source: "admin-simulator",
                latitude: location?.coordinate.latitude,
                longitude: location?.coordinate.longitude,
                accuracy: location?.horizontalAccuracy,
                context: ModelContext(context.container)
            )
        } catch {
            failure = error
        }

        results.insert(
            "\(summary)\n→ \(message ?? "Error: \(failure?.localizedDescription ?? "unknown")")",
            at: 0
        )

        if CaptureLogFeature.isEnabled {
            CaptureLogRecorder.log(
                CaptureLogRecorder.paymentEntry(
                    title: input.title,
                    subtitle: input.subtitle,
                    body: input.body,
                    notificationDate: date,
                    source: .testCapture,
                    suppliedLocation: location,
                    importMessage: message,
                    importError: failure,
                    notificationRequested: CaptureLogRecorder.discoveryNotificationRequested,
                    authorization: .current()
                )
            )
        }
    }
}
#endif
