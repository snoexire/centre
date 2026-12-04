import SwiftUI

// The tab bar is black; each tab's content keeps the blue accent.
struct RootTabView: View {
    var body: some View {
        TabView {
            Tab("Spending", image: "CentreGlyph") {
                ContentView().tint(.accentColor)
            }
            Tab("Split", image: "SplitGlyph") {
                SplitHomeView().tint(.accentColor)
            }
        }
        .tint(.primary)
    }
}
