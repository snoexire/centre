import SwiftUI

// Your name (shown to friends in Split) and, for CUHK students, your
// college or hall (shown next to your name in groups, and where laundry
// and air-con are offered). Asked in setup, and once for people who set
// up Centre before it was. Design: Centre Board › SetupAboutYou.
enum AboutYou {
    struct Profile: Equatable {
        var name: String
        // Nil until answered.
        var isStudent: Bool?
        // A HomeCollege raw value, "" for none; nil until chosen.
        var college: String?
        var photo: Data? = nil

        static var saved: Profile {
            let defaults = UserDefaults.standard
            let college = defaults.string(forKey: HomeCollege.key)
            return Profile(
                name: defaults.string(forKey: SplitStore.myNameKey) ?? "",
                isStudent: college.flatMap { $0.isEmpty ? nil : true },
                college: college,
                photo: ProfilePhoto.data
            )
        }

        var isComplete: Bool {
            guard !name.trimmingCharacters(in: .whitespaces).isEmpty, let isStudent else { return false }
            return !isStudent || college != nil
        }

        func save(to defaults: UserDefaults = .standard) {
            defaults.set(String(name.trimmingCharacters(in: .whitespaces).prefix(40)), forKey: SplitStore.myNameKey)
            defaults.set(isStudent == true ? college ?? "" : "", forKey: HomeCollege.key)
            ProfilePhoto.save(photo)
        }
    }

    // Set up before setup asked for a name and college.
    static var isMissing: Bool {
        let defaults = UserDefaults.standard
        let name = defaults.string(forKey: SplitStore.myNameKey)?.trimmingCharacters(in: .whitespaces) ?? ""
        return name.isEmpty || defaults.object(forKey: HomeCollege.key) == nil
    }

    static let subtitle = "So friends can find you and add you to Split groups. Only people in your groups see this."
}

struct AboutYouFields: View {
    @Binding var profile: AboutYou.Profile

    @State private var avatarID = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                ProfilePhotoPicker(name: profile.name, id: avatarID, photo: $profile.photo)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your name")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    TextField("Name", text: $profile.name)
                        .font(.title3.weight(.semibold))
                        .textContentType(.givenName)
                        .submitLabel(.done)
                }
            }
            .centreCard()

            VStack(alignment: .leading, spacing: 10) {
                Text("Are you a CUHK student?")
                    .font(.headline)
                Picker("Are you a CUHK student?", selection: $profile.isStudent) {
                    Text("Yes").tag(Bool?.some(true))
                    Text("No").tag(Bool?.some(false))
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            if profile.isStudent == true {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Your college or hall")
                        .font(.headline)
                    FlowLayout {
                        ForEach(HomeCollege.choices) { college in
                            chip(Self.chipTitle(college), value: college.rawValue)
                        }
                        chip("None", value: "")
                    }
                }
            }

            Text("Shown next to your name in groups, and used to offer laundry and air-con where you live. Change it any time in the Control panel.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .animation(.smooth, value: profile.isStudent)
    }

    private func chip(_ title: String, value: String) -> some View {
        CentreChip(title: title, isSelected: profile.college == value) {
            profile.college = value
        }
    }

    // "Morningside", "I-House", "Postgraduate Halls".
    static func chipTitle(_ college: CentrePlaceGroup) -> String {
        college == .ihouse ? college.shortName : (college == .pgh ? college.name : HomeCollege.label(for: college))
    }
}

// Shown once to people who set up Centre before setup asked this.
struct AboutYouSheet: View {
    @Environment(\.dismiss)
    private var dismiss

    @Environment(SplitStore.self)
    private var store

    @State private var profile = AboutYou.Profile.saved

    var body: some View {
        OnboardingPage(title: "About you", subtitle: AboutYou.subtitle) {
            AboutYouFields(profile: $profile)
        } footer: {
            OnboardingFooter(title: "Save") {
                profile.save()
                store.setMyPhoto(profile.photo)
                dismiss()
            }
            .disabled(!profile.isComplete)
        }
        .background(Color.centreBackground)
        .interactiveDismissDisabled()
    }
}
