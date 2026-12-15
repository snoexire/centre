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
        .listStyle(.insetGrouped)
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

// Your name and FPS details for Split.
struct SplitProfileView: View {
    @Environment(SplitStore.self)
    private var store

    @AppStorage(SplitStore.myNameKey)
    private var name = ""

    @State private var photo = ProfilePhoto.data
    @State private var avatarID = UUID()

    @AppStorage(SplitStore.fpsKey)
    private var fps = ""

    var body: some View {
        Form {
            Section {
                ProfilePhotoPicker(name: name, id: avatarID, photo: $photo, size: 80)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .onChange(of: photo) {
                        ProfilePhoto.save(photo)
                        store.setMyPhoto(photo)
                    }
            }
            Section {
                TextField("Your name", text: $name)
                    .textContentType(.givenName)
                TextField("FPS ID or phone", text: $fps)
                    .keyboardType(.numbersAndPunctuation)
            } footer: {
                Text("People in your groups see your photo and name. Your FPS details are added to reminders you send, so friends can pay you back.")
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
