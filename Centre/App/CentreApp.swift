import SwiftUI
import SwiftData

@main
@MainActor
struct CentreApp: App {
    @UIApplicationDelegateAdaptor(CentreAppDelegate.self)
    private var appDelegate

    private let expenseEditingRepository: any ExpenseEditingRepository

    @State private var supporterStore = SupporterStore()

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
                .environment(supporterStore)
                .task { await supporterStore.load() }
        }
        .modelContainer(CentreDataStore.container)
    }
}
