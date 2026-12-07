import SwiftUI
import PhotosUI
import UIKit

// Your profile photo, kept on this iPhone and shared with people in your
// Split groups. Stored small (a 160 px square JPEG) so it travels inside
// a group's changes like everything else.
enum ProfilePhoto {
    private static var url: URL {
        URL.applicationSupportDirectory.appending(path: "ProfilePhoto.jpg")
    }

    static var data: Data? { try? Data(contentsOf: url) }

    // A square, small JPEG of the picked image; nil if it can't be read.
    static func prepared(_ picked: Data) -> Data? {
        guard let image = UIImage(data: picked) else { return nil }
        let side: CGFloat = 160
        let scale = side / min(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2,
                                  width: size.width, height: size.height))
        }
        for quality in [0.75, 0.55, 0.35] {
            if let jpeg = square.jpegData(compressionQuality: quality), jpeg.count <= ProfilePhotoLimit.bytes {
                return jpeg
            }
        }
        return nil
    }

    static func save(_ jpeg: Data?) {
        if let jpeg {
            try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try? jpeg.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

// The avatar with a "+" to pick a photo (Centre Board › SetupAboutYou).
struct ProfilePhotoPicker: View {
    let name: String
    let id: UUID
    @Binding var photo: Data?
    var size: CGFloat = 64

    @State private var item: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $item, matching: .images) {
            MemberAvatar(name: name.isEmpty ? "?" : name, id: id, size: size, photo: photo)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: photo == nil ? "plus" : "pencil")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(.systemBackground))
                        .frame(width: 24, height: 24)
                        .background(Color.primary, in: Circle())
                        .overlay(Circle().stroke(Color.centreCard, lineWidth: 2))
                        .offset(x: 2, y: 2)
                }
        }
        .accessibilityLabel(photo == nil ? "Add a photo" : "Change photo")
        .contextMenu {
            if photo != nil {
                Button("Remove photo", systemImage: "trash", role: .destructive) { photo = nil }
            }
        }
        .onChange(of: item) {
            guard let item else { return }
            Task {
                if let picked = try? await item.loadTransferable(type: Data.self),
                   let jpeg = ProfilePhoto.prepared(picked) {
                    photo = jpeg
                }
                self.item = nil
            }
        }
    }
}
