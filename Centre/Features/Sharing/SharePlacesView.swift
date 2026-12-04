import SwiftUI

// Shows exactly what will be shared, then opens the user's mail app.
struct SharePlacesView: View {
    @Environment(\.dismiss)
    private var dismiss

    @Environment(\.openURL)
    private var openURL

    @State private var noMailApp = false

    private let merchants = PlaceSharing.merchants
    private let vendingMachines = PlaceSharing.vendingMachines

    private var appVersion: String {
        CentreVersion.description(info: Bundle.main.infoDictionary ?? [:])
    }

    var body: some View {
        Form {
            if merchants.isEmpty && vendingMachines.isEmpty {
                Section {
                    Text("Nothing new to share. Places you add to Centre yourself will appear here.")
                        .foregroundStyle(.secondary)
                }
            } else {
                if !merchants.isEmpty {
                    Section("Shops") {
                        ForEach(merchants, id: \.name) { merchant in
                            LabeledContent(
                                merchant.name.capitalized,
                                value: "\(merchant.group.shortName) \(merchant.service.rawValue)"
                            )
                        }
                    }
                }

                if !vendingMachines.isEmpty {
                    Section("Vending machines") {
                        ForEach(vendingMachines) { machine in
                            Label(machine.group.name, systemImage: "mappin.and.ellipse")
                        }
                    }
                }

                Section {
                    Button("Share by email") {
                        share()
                    }
                } footer: {
                    Text(
                        "Opens your mail app with this list addressed to \(CentreContact.email). "
                        + "Only shop names, colleges, place types and vending machine spots are "
                        + "included: no amounts, dates, cards or personal details."
                    )
                }
            }
        }
        .navigationTitle("Share new places")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Not now") {
                    PlaceSharing.snooze()
                    dismiss()
                }
            }
        }
        .alert("No mail app found", isPresented: $noMailApp) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Set up Mail, or email \(CentreContact.email) yourself.")
        }
    }

    private func share() {
        guard let url = PlaceSharing.mailtoURL(appVersion: appVersion) else { return }
        openURL(url) { opened in
            if opened {
                PlaceSharing.markAllShared()
                dismiss()
            } else {
                noMailApp = true
            }
        }
    }
}
