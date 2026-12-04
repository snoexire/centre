import SwiftUI
import SwiftData

@main
@MainActor
struct CentreApp: App {
    @UIApplicationDelegateAdaptor(CentreAppDelegate.self)
    private var appDelegate

    private let expenseEditingRepository: any ExpenseEditingRepository

    @State private var supporterStore = SupporterStore()
    @State private var splitStore = SplitStore()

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
            RootTabView()
                .environment(
                    \.expenseEditingRepository,
                    expenseEditingRepository
                )
                .environment(supporterStore)
                .environment(splitStore)
                .task {
                    await supporterStore.load()
                    await PlaceReporter.sendPending()
                }
        }
        .modelContainer(CentreDataStore.container)
    }
}
