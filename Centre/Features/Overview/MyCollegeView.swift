import SwiftUI

// Where you live: a list with a checkmark (no pop-up picker).
struct MyCollegeView: View {
    @AppStorage(HomeCollege.key)
    private var homeCollege = ""

    var body: some View {
        List {
            Section {
                ForEach(HomeCollege.colleges) { row($0.rawValue, HomeCollege.label(for: $0)) }
            }
            Section {
                ForEach(HomeCollege.halls) { row($0.rawValue, HomeCollege.label(for: $0)) }
                row("", "Not in a college or hall")
            } header: {
                Text("Halls")
            } footer: {
                Text("Centre offers laundry and air-con only for payments where you live.")
            }
        }
        .navigationTitle("My college")
    }

    private func row(_ value: String, _ label: String) -> some View {
        Button {
            homeCollege = value
        } label: {
            HStack {
                Text(label).foregroundStyle(.primary)
                Spacer()
                if homeCollege == value {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                }
            }
        }
        // Names in the text colour; only the checkmark is blue.
        .foregroundStyle(.primary)
        .accessibilityAddTraits(homeCollege == value ? .isSelected : [])
    }
}

// Your name and FPS details for Split, and when to ask "Split this?".
struct SplitProfileView: View {
    @AppStorage(SplitStore.myNameKey)
    private var name = ""

    @AppStorage(SplitStore.fpsKey)
    private var fps = ""

    @AppStorage(SplitPrompt.thresholdKey)
    private var thresholdCents = SplitPrompt.defaultThresholdCents

    var body: some View {
        Form {
            Section {
                TextField("Your name", text: $name)
                    .textContentType(.givenName)
                TextField("FPS ID or phone", text: $fps)
                    .keyboardType(.numbersAndPunctuation)
            } footer: {
                Text("People in your groups see your name. Your FPS details are added to reminders you send, so friends can pay you back.")
            }

            Section {
                ForEach(SplitPrompt.thresholdChoices, id: \.self) { cents in
                    Button {
                        thresholdCents = cents
                    } label: {
                        HStack {
                            Text(cents == 0 ? "Never" : "Over \(hkdWhole(cents))")
                                .foregroundStyle(.primary)
                            Spacer()
                            if thresholdCents == cents {
                                Image(systemName: "checkmark")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(thresholdCents == cents ? .isSelected : [])
                }
            } header: {
                Text("Ask to split a payment")
            } footer: {
                Text("Centre asks once if you'd like to split a payment over this amount.")
            }
        }
        .navigationTitle("Split profile")
    }

    // "Anvay · FPS" for the Control panel row.
    static func summary(name: String, fps: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespaces)
        let hasFPS = !fps.trimmingCharacters(in: .whitespaces).isEmpty
        let parts = [name.isEmpty ? nil : name, hasFPS ? "FPS" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
