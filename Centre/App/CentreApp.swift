import SwiftUI
import SwiftData

@main
@MainActor
struct CentreApp: App {
    @UIApplicationDelegateAdaptor(CentreAppDelegate.self)
    private var appDelegate

    private let expenseEditingRepository: any ExpenseEditingRepository

    init() {
        expenseEditingRepository = LocalExpenseEditingRepository(
            container: CentreDataStore.container
        )
        PaymentImportService.clearStoredNotificationText(
            container: CentreDataStore.container
        )
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(
                    \.expenseEditingRepository,
                    expenseEditingRepository
                )
        }
        .modelContainer(CentreDataStore.container)
    }
}
