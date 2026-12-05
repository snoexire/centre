import SwiftData

@MainActor
enum CentreDataStore {
    static let container: ModelContainer = {
        do {
            // Payments stay on this iPhone. Without .none, SwiftData would
            // sync them to iCloud because the app has a CloudKit container
            // (used only for Split and sending learned places).
            let configuration = ModelConfiguration(cloudKitDatabase: .none)
            return try ModelContainer(
                for: CentreExpense.self,
                PaymentImportEvent.self,
                PaymentSourceSettings.self,
                CentreBundle.self,
                configurations: configuration
            )
        } catch {
            fatalError(
                "Could not open Centre database: \(error)"
            )
        }
    }()
}
