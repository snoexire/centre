import SwiftUI

// Spending | Bundles | Split. Ink (black, white in dark mode) is the
// tint for the tab bar and everything in it; settings-style screens
// switch to blue with .settingsTint().
struct RootTabView: View {
    private enum Page { case spending, bundles, split }

    @State private var page = Page.spending

    @ObservedObject private var notificationRouter = CentreNotificationRouter.shared

    var body: some View {
        TabView(selection: $page) {
            Tab("Spending", image: "CentreGlyph", value: .spending) {
                ContentView()
            }
            Tab("Bundles", systemImage: "shippingbox", value: .bundles) {
                NavigationStack {
                    BundleListView()
                }
            }
            Tab("Split", image: "SplitGlyph", value: Page.split) {
                SplitHomeView()
            }
        }
        .tint(.primary)
        // A tapped payment notification opens the payment in Spending.
        .onChange(of: notificationRouter.pendingExpenseID, initial: true) { _, id in
            if id != nil { page = .spending }
        }
    }
}
