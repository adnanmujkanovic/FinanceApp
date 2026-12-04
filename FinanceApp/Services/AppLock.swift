import Foundation
import LocalAuthentication
import Observation
import SwiftUI

/// Optional Face ID / passcode lock, because the app shows household finances.
/// Widgets still show "left today" on the lock screen by design; only the app is gated.
@Observable
@MainActor
final class AppLock {
    private(set) var isEnabled: Bool
    private(set) var isLocked: Bool
    private var authenticating = false

    init() {
        let enabled = AppGroup.defaults.bool(forKey: "appLockEnabled")
        isEnabled = enabled
        isLocked = enabled
    }

    func setEnabled(_ on: Bool) {
        isEnabled = on
        AppGroup.defaults.set(on, forKey: "appLockEnabled")
        if !on { isLocked = false }
    }

    func lockIfNeeded() {
        if isEnabled { isLocked = true }
    }

    func unlock() async {
        guard isEnabled, isLocked, !authenticating else { return }
        authenticating = true
        defer { authenticating = false }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            isLocked = false // no passcode set on the device: nothing to authenticate against
            return
        }
        if let ok = try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your expenses"), ok {
            isLocked = false
        }
    }
}

struct LockScreen: View {
    let lock: AppLock

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("Finance is locked").font(.title3.weight(.semibold))
            Button("Unlock") { Task { await lock.unlock() } }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .task { await lock.unlock() }
    }
}
