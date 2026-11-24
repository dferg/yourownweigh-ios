import OSLog
import UIKit
import YOWKit

/// Silent pushes from the server: "there is a new reading, come and get it".
/// The push carries no data. Nothing is shown to the user, so no notification
/// permission is needed.
private let log = Logger(subsystem: "yourownweigh", category: "push")

final class PushDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        log.info("Push token received")
        Task { await AppModel.shared.pushTokenChanged(token) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        log.error("No push token: \(error.localizedDescription, privacy: .public)")
        Task { await AppModel.shared.pushTokenChanged(nil) }
    }

    func application(
        _ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        let before = AppModel.shared.lastSync
        await AppModel.shared.sync()
        let synced = AppModel.shared.lastSync != before
        log.info("Push wake-up, synced: \(synced)")
        return synced ? .newData : .failed
    }
}

enum PushState: Equatable {
    /// Not asked yet, or no server connected.
    case unknown
    case enabled
    /// The server accepts registrations but has no Apple push key.
    case serverHasNoKey
    /// The server is older than the push feature.
    case serverUnsupported
    /// This build or device cannot receive pushes (for example the simulator).
    case deviceUnavailable
    case failed(String)

    var title: String {
        switch self {
        case .unknown: String(localized: "Checking…")
        case .enabled: String(localized: "On")
        case .serverHasNoKey: String(localized: "Server has no push key")
        case .serverUnsupported: String(localized: "Not supported by this server")
        case .deviceUnavailable: String(localized: "Not available on this device")
        case .failed: String(localized: "Could not register")
        }
    }
}

extension PushEnvironment {
    static var current: PushEnvironment {
        #if DEBUG
        .development
        #else
        .production
        #endif
    }
}
