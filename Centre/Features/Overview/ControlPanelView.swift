import SwiftUI

struct ControlPanelView: View {
    @Environment(\.dismiss)
    private var dismiss

    @ObservedObject var purchaseLocationTester: CentreLocationTester
    let createTestPurchase: () -> Void

    var body: some View {
        List {
            Section("Payments") {
                NavigationLink {
                    PaymentSourcesView()
                } label: {
                    Label("Cards to record", systemImage: "creditcard")
                }

                NavigationLink {
                    PaymentSetupView()
                } label: {
                    Label("Payment Setup", systemImage: "questionmark.circle")
                }
            }

            if CaptureLogFeature.isEnabled {
                Section("Beta diagnostics") {
                    NavigationLink {
                        CaptureLogView()
                    } label: {
                        Label("Capture Log", systemImage: "list.bullet.rectangle")
                    }
                }
            }

            Section("About") {
                LabeledContent("Centre Beta 1") {
                    Text(CentreVersion.description(info: Bundle.main.infoDictionary ?? [:]))
                }
                NavigationLink("Beta Terms") {
                    BetaTermsView()
                }
                NavigationLink("Privacy") {
                    CentrePrivacyView()
                }
            }

            #if DEBUG
            Section("Development") {
                NavigationLink {
                    LocationTestView(
                        purchaseLocationTester: purchaseLocationTester,
                        createTestPurchase: createTestPurchase
                    )
                } label: {
                    Label("Admin Tools", systemImage: "wrench.and.screwdriver")
                }
            }
            #endif
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Control panel")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    dismiss()
                }
            }
        }
        .tint(.indigo)
    }
}
