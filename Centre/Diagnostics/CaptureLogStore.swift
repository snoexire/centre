import Foundation
import Observation

// Keeps the most recent capture log entries in a JSON file inside Centre's
// own Application Support directory. This is separate from the SwiftData
// store, so the expense database schema is unchanged.
@Observable
@MainActor
final class CaptureLogStore {
    static let maximumEntries = 200

    static let shared = CaptureLogStore(fileURL: defaultFileURL)

    // Newest first.
    private(set) var entries: [CaptureLogEntry] = []
    private(set) var lastError: String?

    private let fileURL: URL
    private let isEnabled: Bool

    init(fileURL: URL, isEnabled: Bool = CaptureLogFeature.isEnabled) {
        self.fileURL = fileURL
        self.isEnabled = isEnabled
        load()
    }

    func append(_ entry: CaptureLogEntry) {
        guard isEnabled else { return }
        entries.insert(entry, at: 0)
        if entries.count > Self.maximumEntries {
            entries.removeLast(entries.count - Self.maximumEntries)
        }
        persist()
    }

    func clear() {
        entries = []
        do {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
            lastError = nil
        } catch {
            lastError = "Could not clear the capture log file: \(error.localizedDescription)"
        }
    }

    private func load() {
        guard isEnabled,
              let data = try? Data(contentsOf: fileURL) else {
            return
        }
        do {
            entries = try JSONDecoder().decode([CaptureLogEntry].self, from: data)
        } catch {
            // Keep the unreadable file untouched until the next write or clear.
            lastError = "The saved capture log could not be read: \(error.localizedDescription)"
        }
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(entries)
            // Readable after first unlock so the Shortcut can log while locked.
            try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            // Diagnostics hold precise locations; keep them out of device backups.
            var url = fileURL
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
            lastError = nil
        } catch {
            lastError = "The capture log could not be saved: \(error.localizedDescription)"
        }
    }

    private static var defaultFileURL: URL {
        URL.applicationSupportDirectory
            .appending(path: "Diagnostics", directoryHint: .isDirectory)
            .appending(path: "CaptureLog.json")
    }
}
