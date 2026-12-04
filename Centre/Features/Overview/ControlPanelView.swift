import SwiftUI

struct ControlPanelView: View {
    @Environment(\.dismiss)
    private var dismiss

    @AppStorage(HomeCollege.key)
    private var homeCollege = ""

    @AppStorage(PlaceSharing.askKey)
    private var askToShare = true

    @AppStorage(OnboardingView.completedKey)
    private var onboardingCompleted = true

    @AppStorage(SplitStore.myNameKey)
    private var splitName = ""

    @AppStorage(SplitStore.fpsKey)
    private var fps = ""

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

                Button {
                    dismiss()
                    onboardingCompleted = false
                } label: {
                    Label("Run Setup Again", systemImage: "arrow.counterclockwise")
                }
            }

            Section {
                TextField("Your name", text: $splitName)
                    .textContentType(.givenName)
                TextField("FPS ID or phone", text: $fps)
                    .keyboardType(.numbersAndPunctuation)
            } header: {
                Text("Split")
            } footer: {
                Text("Your FPS details are added to reminders you send, so friends can pay you back.")
            }

            Section {
                Picker("My college", selection: $homeCollege) {
                    Text("Not set").tag("")
                    ForEach(HomeCollege.choices) { group in
                        Text(group.name).tag(group.rawValue)
                    }
                }
            } footer: {
                Text("Laundry and air-con are only offered for payments in your college.")
            }

            Section {
                NavigationLink {
                    SharePlacesView()
                } label: {
                    LabeledContent("Share new places") {
                        Text("\(PlaceSharing.count)")
                    }
                }
                Toggle("Ask me to share new places", isOn: $askToShare)
                Button("Forget learned places", role: .destructive) {
                    LearnedMerchants.forgetAll()
                    LearnedVendingMachines.forgetAll()
                }
            } footer: {
                Text("Places you teach Centre stay on this iPhone unless you choose to share them.")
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

            Section {
                NavigationLink {
                    SupportCentreView()
                } label: {
                    Label("Support Centre", systemImage: "heart")
                }
            } footer: {
                Text("Centre is free. Supporters chip in once and get a few extras.")
            }

            Section {
                LabeledContent("Centre Beta 1") {
                    Text(CentreVersion.description(info: Bundle.main.infoDictionary ?? [:]))
                }
                NavigationLink("Beta Terms") {
                    BetaTermsView()
                }
                NavigationLink("Privacy") {
                    CentrePrivacyView()
                }
            } header: {
                Text("About")
            } footer: {
                Text("Campus place data © OpenStreetMap contributors, ODbL.")
            }

            #if DEBUG
            Section("Development") {
                NavigationLink {
                    LocationTestView()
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
    }
}
