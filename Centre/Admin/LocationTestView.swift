import SwiftUI
import CoreLocation
import MapKit

// MARK: - Development admin tools

#if DEBUG
struct LocationTestView: View {
    @StateObject
    private var tester = CentreLocationTester()

    var body: some View {
        List {
                Section {
                    NavigationLink {
                        PaymentSimulatorView()
                    } label: {
                        Label(
                            "Payment Simulator",
                            systemImage: "play.rectangle.on.rectangle"
                        )
                    }
                } footer: {
                    Text(
                        "Simulate any card or Octopus payment with any merchant, amount, time and location."
                    )
                }

                AdminTransactionCleanupView()

                Section {
                    Button("Forget learned vending machines", role: .destructive) {
                        LearnedVendingMachines.forgetAll()
                    }
                    Button("Forget learned merchants", role: .destructive) {
                        LearnedMerchants.forgetAll()
                    }
                } footer: {
                    Text("What Centre learned when you placed payments yourself.")
                }

                Section("Location") {
                    Button {
                        tester.requestLocation()
                    } label: {
                        HStack {
                            Label(
                                "Get current location",
                                systemImage: "location.fill"
                            )

                            Spacer()

                            if tester.isRequesting {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(tester.isRequesting)

                    Text(tester.status)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let location = tester.location {
                    Section("Position") {
                        locationMap(location)

                        LabeledContent(
                            "Latitude",
                            value: String(
                                format: "%.6f",
                                location.coordinate.latitude
                            )
                        )

                        LabeledContent(
                            "Longitude",
                            value: String(
                                format: "%.6f",
                                location.coordinate.longitude
                            )
                        )

                        LabeledContent(
                            "Reported accuracy",
                            value: String(
                                format: "±%.0f metres",
                                location.horizontalAccuracy
                            )
                        )

                        LabeledContent(
                            "Captured",
                            value: location.timestamp.formatted(
                                date: .abbreviated,
                                time: .standard
                            )
                        )

                        Text(
                            """
                            The accuracy circle is an estimate, \
                            not proof of a payment location.
                            """
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
        .navigationTitle("Admin Tools")
        .navigationBarTitleDisplayMode(.inline)
        .tint(.indigo)
    }

    private func locationMap(
        _ location: CLLocation
    ) -> some View {
        Map(
            initialPosition: .region(
                MKCoordinateRegion(
                    center: location.coordinate,
                    span: MKCoordinateSpan(
                        latitudeDelta: 0.004,
                        longitudeDelta: 0.004
                    )
                )
            )
        ) {
            Annotation(
                "Captured location",
                coordinate: location.coordinate
            ) {
                Image(
                    systemName: "location.circle.fill"
                )
                .font(.title)
                .foregroundStyle(.indigo)
                .padding(6)
                .background(
                    .background,
                    in: Circle()
                )
            }

            MapCircle(
                center: location.coordinate,
                radius: location.horizontalAccuracy
            )
            .foregroundStyle(
                .indigo.opacity(0.15)
            )
        }
        .frame(height: 250)
        .id(location.timestamp)
    }
}
#endif
