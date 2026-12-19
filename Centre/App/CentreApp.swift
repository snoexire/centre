import SwiftUI
import SwiftData

@main
@MainActor
struct CentreApp: App {
    @UIApplicationDelegateAdaptor(CentreAppDelegate.self)
    private var appDelegate

    private let expenseEditingRepository: any ExpenseEditingRepository

    @State private var connectivity = Connectivity.shared
    @State private var supporterStore = SupporterStore()
    @State private var splitStore: SplitStore
    @State private var splitSync: SplitSync

    @Environment(\.scenePhase)
    private var scenePhase

    init() {
        let store = SplitStore()
        _splitStore = State(initialValue: store)
        _splitSync = State(initialValue: SplitSync(store: store))
        expenseEditingRepository = LocalExpenseEditingRepository(
            container: CentreDataStore.container
        )
        PaymentImportService.clearStoredNotificationText(
            container: CentreDataStore.container
        )
        #if DEBUG
        // For screenshots: launch with -centreSampleData to fill an empty
        // app with sample payments.
        if ProcessInfo.processInfo.arguments.contains("-centreSampleData") {
            SampleTransactions.addIfNone(to: ModelContext(CentreDataStore.container))
        }
        #endif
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
                .environment(splitSync)
                .task {
                    await PlaceFill.fillWaiting(in: CentreDataStore.container.mainContext)
                }
                .task {
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-centreSampleData") {
                        SampleTransactions.addSampleGroups(to: splitStore)
                    }
                    #endif
                    await supporterStore.load()
                    await PlaceReporter.sendPending()
                    await SharedShops.shared.sendPending()
                    await ForeignRates.fillWaiting(context: CentreDataStore.container.mainContext)
                }
        }
        .modelContainer(CentreDataStore.container)
        .onChange(of: connectivity.isOnline) {
            if connectivity.isOnline && scenePhase == .active {
                Task { await PlaceFill.fillWaiting(in: CentreDataStore.container.mainContext) }
            }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                Task { await splitSync.fetch() }
                Task { await PlaceFill.fillWaiting(in: CentreDataStore.container.mainContext) }
                Task { await ForeignRates.fillWaiting(context: CentreDataStore.container.mainContext) }
            }
        }
    }
}
