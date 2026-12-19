import SwiftUI
import SwiftData

// Settings. A settings-style list, so tappable text is blue (the
// presenter applies .settingsTint()). Row icons are plain symbols in
// the text colour.
struct ControlPanelView: View {
    @Environment(\.dismiss)
    private var dismiss

    @AppStorage(HomeCollege.key)
    private var homeCollege = ""

    @State private var permissions = OnboardingPermissions()

    @AppStorage(PlaceReporter.enabledKey)
    private var sendLearnedPlaces = true

    @AppStorage(SplitStore.myNameKey)
    private var splitName = ""

    @AppStorage(SplitStore.fpsKey)
    private var fps = ""

    @Query private var sources: [PaymentSourceSettings]

    @AppStorage(MonthlyBudget.key)
    private var usualBudgetCents = 0

    @AppStorage(MonthlyBudget.overridesKey)
    private var budgetOverrides = ""

    @State private var editingBudget = false

    private var thisMonthBudget: Int {
        MonthlyBudget.cents(for: Date(), usual: usualBudgetCents, overrides: budgetOverrides)
    }

    private var recordingCards: Int {
        sources.filter { $0.recordingEnabled && !$0.isRemoved }.count
    }

    private var collegeLabel: String {
        CentrePlaceGroup(rawValue: homeCollege).map { HomeCollege.label(for: $0) } ?? "Not set"
    }

    var body: some View {
        List {
            PermissionWarnings(permissions: permissions)

            Section {
                NavigationLink {
                    PaymentSourcesView()
                } label: {
                    row("Cards to record", symbol: "creditcard.fill",
                        value: recordingCards > 0 ? "\(recordingCards)" : nil)
                }
                NavigationLink {
                    PaymentSetupView()
                } label: {
                    row("Payment Setup", symbol: "wand.and.stars")
                }
                Button {
                    editingBudget = true
                } label: {
                    HStack {
                        row("Monthly budget", symbol: "chart.pie.fill",
                            value: thisMonthBudget > 0 ? hkdWhole(thisMonthBudget) : "Not set")
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .foregroundStyle(.primary)
            }

            Section {
                NavigationLink {
                    MyCollegeView()
                } label: {
                    row("My college", symbol: "graduationcap.fill", value: collegeLabel)
                }
                NavigationLink {
                    SplitProfileView()
                } label: {
                    row("Split profile", symbol: "person.crop.circle.fill",
                        value: SplitProfileView.summary(name: splitName, fps: fps) ?? "Not set")
                }
            } header: {
                Text("You")
            } footer: {
                Text("Laundry and air-con are only offered in your college. Your Split name, picture and FPS details are shown to people in your groups.")
            }

            Section {
                Toggle(isOn: $sendLearnedPlaces) {
                    Label {
                        Text("Help improve places")
                    } icon: {
                        Image(systemName: "mappin.and.ellipse")
                            .foregroundStyle(.primary)
                    }
                }
                // Switches stay Apple green, as on the board.
                .tint(.green)
            } footer: {
                Text("New shops and vending machines you teach Centre are sent to Centre so they can be added for everyone. Never amounts, dates or cards.")
            }

            if SupportCentreView.isAvailable {
                Section {
                    NavigationLink {
                        SupportCentreView()
                    } label: {
                        row("Support Centre", symbol: "heart.fill")
                    }
                }
            }

            Section {
                NavigationLink("Privacy Policy") { CentrePrivacyView() }
                NavigationLink("Terms of Use") { TermsView() }
                LabeledContent("Contact") { CentreContactLink() }
                LabeledContent("Version") {
                    Text(CentreVersion.description(info: Bundle.main.infoDictionary ?? [:]))
                        .monospacedDigit()
                }
            } header: {
                Text("About")
            } footer: {
                Text("Places include data from © OpenStreetMap contributors and Overture Maps Foundation. Nearby shops from Google Maps and Apple Maps.")
            }

            #if DEBUG
            Section {
                NavigationLink {
                    AdminToolsView()
                } label: {
                    row("Admin Tools", symbol: "wrench.and.screwdriver.fill")
                }
            } header: {
                Text("Debug builds only")
            } footer: {
                Text("Payment Simulator, Run Setup Again, Capture Log.")
            }
            #endif
        }
        .listStyle(.insetGrouped)
        .modifier(RefreshPermissions(permissions: permissions))
        .navigationTitle("Control panel")
        .sheet(isPresented: $editingBudget) {
            MonthlyBudgetEditor()
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
                    .fontWeight(.semibold)
            }
        }
    }

    // A plain symbol in the text colour, the title, and an optional value.
    private func row(_ title: String, symbol: String, value: String? = nil) -> some View {
        LabeledContent {
            if let value {
                Text(value)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        } label: {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol)
                    .foregroundStyle(.primary)
            }
        }
    }
}
