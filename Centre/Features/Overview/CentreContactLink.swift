import SwiftUI

enum CentreContact {
    // Change Centre's contact address here only.
    static let email = "centreinfo@nonauthors.com"
}

struct CentreContactLink: View {
    var body: some View {
        if let url = URL(string: "mailto:\(CentreContact.email)") {
            Link(CentreContact.email, destination: url)
        } else {
            Text(CentreContact.email)
        }
    }
}
