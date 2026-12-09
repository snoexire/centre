import CloudKit
import UIKit
import UserNotifications
import Combine

// Remembers which detected card a notification asks us to open.

@MainActor
final class CentreNotificationRouter: ObservableObject {
    static let shared = CentreNotificationRouter()

    @Published var pendingCardSourceID: String?
    // A recorded payment whose notification was tapped.
    @Published var pendingExpenseID: String?

    private init() {}
}

// Receives notification events.

@MainActor
final class CentreAppDelegate: NSObject,
    UIApplicationDelegate,
    UNUserNotificationCenterDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions:
            [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Silent pushes tell Split a shared group changed. No permission
        // prompt: these never show anything.
        application.registerForRemoteNotifications()
        return true
    }

    // Lets Centre open iCloud share links for Split groups.
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        // Opened from a share link while Centre wasn't running.
        if let metadata = options.cloudKitShareMetadata {
            Task { try? await SplitSync.shared?.accept(metadata) }
        }
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = CentreSceneDelegate.self
        return configuration
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler:
            @escaping @Sendable (
                UNNotificationPresentationOptions
            ) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler:
            @escaping @Sendable () -> Void
    ) {
        guard response.actionIdentifier
            == UNNotificationDefaultActionIdentifier else {
            completionHandler()
            return
        }

        let userInfo = response.notification.request.content.userInfo
        if let expenseID = userInfo[PaymentNotifications.expenseIDKey] as? String {
            Task { @MainActor in
                CentreNotificationRouter.shared.pendingExpenseID = expenseID
                completionHandler()
            }
            return
        }

        guard let sourceID = userInfo[CardDiscoveryNotifications.sourceIDKey] as? String else {
            completionHandler()
            return
        }

        Task { @MainActor in
            CentreNotificationRouter.shared.pendingCardSourceID = sourceID
            completionHandler()
        }
    }
}

// Accepts a Split group's iCloud share link, at launch or while running.
// SwiftUI still sets up the window; this only adds share links.
final class CentreSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene,
                     userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        accept(cloudKitShareMetadata)
    }

    private func accept(_ metadata: CKShare.Metadata) {
        Task { try? await SplitSync.shared?.accept(metadata) }
    }
}
