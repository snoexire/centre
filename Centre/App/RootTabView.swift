import SwiftUI

// Spending | Bundles | Split. Ink (black, white in dark mode) is the
// tint for the tab bar and everything in it; settings-style screens
// switch to blue with .settingsTint().
struct RootTabView: View {
    var body: some View {
        TabView {
            Tab("Spending", image: "CentreGlyph") {
                ContentView()
            }
            Tab("Bundles", systemImage: "shippingbox") {
                NavigationStack {
                    BundleListView()
                }
            }
            Tab("Split", image: "SplitGlyph") {
                SplitHomeView()
            }
        }
        .tint(.primary)
    }
}
