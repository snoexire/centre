import Foundation

// Beta-only diagnostics switch.
//
// The Capture Log is visible and records entries in Debug and in the current
// Beta 1 Release build. For any public release, add `CENTRE_PUBLIC_RELEASE`
// to the Centre target's Swift Active Compilation Conditions (Release). That
// hides the Settings entry and turns every logging call into a no-op.
enum CaptureLogFeature {
    nonisolated static var isEnabled: Bool {
        #if CENTRE_PUBLIC_RELEASE
        false
        #else
        true
        #endif
    }
}
