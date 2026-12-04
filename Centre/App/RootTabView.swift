import SwiftUI

struct RootTabView: View {
    var body: some View {
        TabView {
            Tab("Spending", systemImage: "chart.pie") { ContentView() }
            Tab("Split", systemImage: "person.2") { SplitHomeView() }
        }
    }
}
