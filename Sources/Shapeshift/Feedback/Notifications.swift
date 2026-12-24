import Foundation
import UserNotifications

/// Local notifications with "Reveal in Finder" and "Undo" actions. Nothing leaves the Mac.
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    private static let category = "conversion"
    private static let reveal = "reveal"
    private static let undo = "undo"

    var onReveal: (UUID) -> Void = { _ in }
    var onUndo: (UUID) -> Void = { _ in }

    /// UNUserNotificationCenter only works inside a bundled app (not `swift run`).
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    func setUp() {
        guard let center else { return }
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [
                UNNotificationAction(identifier: Self.reveal, title: "Reveal in Finder", options: [.foreground]),
                UNNotificationAction(identifier: Self.undo, title: "Undo", options: [.destructive]),
            ], intentIdentifiers: []),
        ])
    }

    func post(title: String, body: String, entry: UUID?) {
        guard let center else { return }
        Task {
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            if let entry {
                content.categoryIdentifier = Self.category
                content.userInfo = ["entry": entry.uuidString]
            }
            try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        guard let raw = response.notification.request.content.userInfo["entry"] as? String,
              let id = UUID(uuidString: raw) else { return }
        await MainActor.run {
            switch action {
            case Self.undo: onUndo(id)
            case Self.reveal, UNNotificationDefaultActionIdentifier: onReveal(id)
            default: break
            }
        }
    }
}
