import SwiftUI
import Foundation

struct CentreContactLink: View {
    var body: some View {
        if let url = URL(string: "mailto:noauthors@gmail.com") {
            Link("noauthors@gmail.com", destination: url)
        } else {
            Text("noauthors@gmail.com")
        }
    }
}
