import SwiftUI
import LocalAuthentication

/// Optional app lock: Face ID, Touch ID or Optic ID, falling back to the device passcode
/// (the Mac password on a Mac). Off by default and kept per device, like the system setting it leans on.
@MainActor @Observable
final class AppLock {
    static let shared = AppLock()
    static let key = "appLockEnabled"
    /// Seconds away before the app locks again (Settings > Privacy > Lock after). 0 = right away.
    static let delayKey = "appLockDelay"
    /// Settings > Privacy > Hide amounts on Home.
    static let hideAmountsKey = "hideAmountsOnHome"

    /// The choices for Lock after, in seconds, with their labels.
    static let delays: [(seconds: Int, label: String)] = [
        (0, "Immediately"), (60, "1 minute away"), (300, "5 minutes away"),
        (900, "15 minutes away"), (3600, "1 hour away"),
    ]

    static func delayLabel(_ seconds: Int) -> String {
        delays.first { $0.seconds == seconds }?.label ?? "Immediately"
    }

    /// True while the app's content must stay behind the lock screen.
    private(set) var isLocked: Bool
    /// The system prompt is up. Stops two windows (iPad, Mac) from asking at the same time.
    private(set) var isAuthenticating = false

    private init() {
        isLocked = UserDefaults.standard.bool(forKey: Self.key)
    }

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.key) }

    /// When the whole app last went to the background, while waiting out Lock after.
    private var awaySince: Date?

    /// Called when the whole app goes to the background: locks now, or starts the Lock after clock.
    func lock() {
        guard isEnabled else { return }
        let delay = UserDefaults.standard.integer(forKey: Self.delayKey)
        if delay <= 0 { isLocked = true } else if awaySince == nil { awaySince = .now }
    }

    /// Called when a window comes back: locks if the app was away longer than Lock after.
    func cameBack() {
        guard let since = awaySince else { return }
        awaySince = nil
        let delay = UserDefaults.standard.integer(forKey: Self.delayKey)
        if isEnabled, Date.now.timeIntervalSince(since) >= Double(delay) { isLocked = true }
    }

    /// Shows the system prompt and opens the app when it succeeds. Does nothing if already open.
    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        if await authenticate(reason: "Unlock to see your money") { isLocked = false }
    }

    /// Turns the lock on or off after the person proves it's them, so it can't be switched by
    /// accident and they know it works before relying on it. Returns whether it changed.
    @discardableResult
    func setEnabled(_ on: Bool) async -> Bool {
        guard on != isEnabled, !isAuthenticating else { return false }
        let reason = on ? "Turn on app lock" : "Turn off app lock"
        guard await authenticate(reason: reason) else { return false }
        UserDefaults.standard.set(on, forKey: Self.key)
        isLocked = false
        awaySince = nil
        return true
    }

    private func authenticate(reason: String) async -> Bool {
        isAuthenticating = true
        defer { isAuthenticating = false }
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    // MARK: What this device can do

    /// False when the device has no passcode set, so there is nothing to lock with.
    static var isAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    /// "Face ID", "Touch ID", "Optic ID", or the passcode when the device has no biometrics.
    static var methodName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default:
            #if os(macOS)
            return "your password"
            #else
            return "your passcode"
            #endif
        }
    }

    /// SF Symbol for the method.
    static var methodIcon: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "opticid"
        default: return "lock"
        }
    }
}
