import SwiftUI

struct ControlPanelView: View {
    @Environment(\.dismiss)
    private var dismiss

    @AppStorage(HomeCollege.key)
    private var homeCollege = ""

    @AppStorage(OnboardingView.completedKey)
    private var onboardingCompleted = true

    @State private var permissions = OnboardingPermissions()

    @AppStorage(PlaceReporter.enabledKey)
    private var sendLearnedPlaces = true

    @AppStorage(SplitStore.myNameKey)
    private var splitName = ""

    @AppStorage(SplitStore.fpsKey)
    private var fps = ""

    @AppStorage(SplitPrompt.thresholdKey)
    private var splitThresholdCents = SplitPrompt.defaultThresholdCents

    var body: some View {
        List {
            PermissionWarnings(permissions: permissions)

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
                Picker("Ask to split over", selection: $splitThresholdCents) {
                    ForEach(SplitPrompt.thresholdChoices, id: \.self) { cents in
                        Text(cents == 0 ? "Off" : hkd(cents)).tag(cents)
                    }
                }
            } header: {
                Text("Split")
            } footer: {
                Text("Your FPS details are added to reminders you send, so friends can pay you back. Centre asks once if you'd like to split a payment over this amount.")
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
                Toggle("Help improve places", isOn: $sendLearnedPlaces)
                Button("Forget learned places", role: .destructive) {
                    LearnedMerchants.forgetAll()
                    LearnedVendingMachines.forgetAll()
                }
            } footer: {
                Text("Shops and vending machines you teach Centre are recognised next time. With Help improve places on, they're also sent to Centre so they can be added for everyone: shop name, college and place type, or a vending machine's spot. Never amounts, dates, cards or payments.")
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
        .modifier(RefreshPermissions(permissions: permissions))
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
