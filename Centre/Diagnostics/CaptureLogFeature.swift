import Foundation

// The Capture Log records notification text and precise locations to help
// debug payment capture. Its screen is under Admin Tools, which only exists
// in Debug builds, so it records only there: TestFlight and App Store
// builds never keep these diagnostics.
enum CaptureLogFeature {
    nonisolated static var isEnabled: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }
}
