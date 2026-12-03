import SwiftUI
import UIKit
import UserNotifications

/// Receives the phone's APNs token so the server can alert it ("a task was assigned to you").
final class PushAppDelegate: NSObject, UIApplicationDelegate {
    static let tokenKey = "apnsToken"

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        // Only announce a new token; re-announcing the same one would loop with the registration call.
        guard AppGroup.defaults.string(forKey: Self.tokenKey) != token else { return }
        AppGroup.defaults.set(token, forKey: Self.tokenKey)
        AppGroup.defaults.removeObject(forKey: PushRegistration.uploadedKey)
        NotificationCenter.default.post(name: .apnsTokenChanged, object: nil)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Normal on the simulator and on builds without the push entitlement; local reminders still work.
    }
}

extension Notification.Name {
    static let apnsTokenChanged = Notification.Name("apnsTokenChanged")
}

@MainActor
enum PushRegistration {
    static let uploadedKey = "apnsTokenUploaded"

    /// Asks for permission if needed, registers with Apple, and uploads the token once there is one.
    static func sync(auth: AuthService) async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        UIApplication.shared.registerForRemoteNotifications()
        guard let token = AppGroup.defaults.string(forKey: PushAppDelegate.tokenKey),
              AppGroup.defaults.string(forKey: uploadedKey) != token,
              let household = auth.householdID,
              let access = try? await auth.validAccessToken() else { return }
        #if DEBUG
        let env = "sandbox"
        #else
        let env = "production"
        #endif
        let row: [String: String] = ["token": token, "household_id": household.uuidString.lowercased(), "env": env]
        guard let body = try? JSONEncoder().encode(row) else { return }
        let ok = (try? await SupabaseAPI.send(
            "POST", path: "rest/v1/device_tokens", query: [URLQueryItem(name: "on_conflict", value: "token")],
            body: body, token: access,
            headers: ["Prefer": "resolution=merge-duplicates,return=minimal"]
        )) != nil
        if ok { AppGroup.defaults.set(token, forKey: uploadedKey) }
    }
}
