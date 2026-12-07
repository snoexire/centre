import SwiftUI

// A person's picture: their photo, or initials on a flat colour circle
// like a Contacts monogram. The colour comes from the member's ID so it
// stays the same everywhere.
struct MemberAvatar: View {
    let name: String
    let id: UUID
    var size: CGFloat = 32
    var photo: Data? = nil

    static let palette: [Color] = [.orange, .blue, .purple, .teal, .yellow, .pink, .indigo, .green]

    static func initials(of name: String) -> String {
        let words = name.split(separator: " ").prefix(2)
        let letters = words.compactMap(\.first).map { String($0).uppercased() }
        return letters.isEmpty ? "?" : letters.joined()
    }

    static func color(for id: UUID) -> Color {
        let sum = id.uuidString.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[sum % palette.count]
    }

    var body: some View {
        Group {
            if let photo, let image = UIImage(data: photo) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                Text(Self.initials(of: name))
                    .font(.system(size: size * 0.37, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Self.color(for: id), in: Circle())
            }
        }
        .accessibilityHidden(true)
    }
}

// Up to three overlapping pictures, the last one "+N" for the rest.
struct AvatarStack: View {
    let members: [SplitMember]
    var size: CGFloat = 30
    var limit = 3

    var body: some View {
        let shown = members.count > limit ? Array(members.prefix(limit - 1)) : members
        let extra = members.count - shown.count
        HStack(spacing: -size * 0.3) {
            ForEach(shown) { member in
                MemberAvatar(name: member.displayName, id: member.id, size: size, photo: member.photo)
                    .overlay(Circle().stroke(Color.centreCard, lineWidth: 2))
            }
            if extra > 0 {
                Text("+\(extra)")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Color.gray, in: Circle())
                    .overlay(Circle().stroke(Color.centreCard, lineWidth: 2))
            }
        }
        .accessibilityHidden(true)
    }
}
