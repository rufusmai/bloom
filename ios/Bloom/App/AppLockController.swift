import LocalAuthentication
import Observation
import SwiftUI
import UIKit

/// How the device can unlock bloom.
enum AppLockMethod: Equatable, Sendable {
    case faceID
    case touchID
    case opticID
    /// No biometrics enrolled: the device passcode.
    case passcode
    /// The device has no passcode, so the lock cannot be turned on.
    case unavailable

    var toggleTitle: LocalizedStringResource {
        switch self {
        case .faceID: "Lock bloom with Face ID"
        case .touchID: "Lock bloom with Touch ID"
        case .opticID: "Lock bloom with Optic ID"
        case .passcode, .unavailable: "Lock bloom with your passcode"
        }
    }

    var explanation: LocalizedStringResource {
        switch self {
        case .faceID: "bloom asks for Face ID whenever you open it and hides your data in the app switcher."
        case .touchID: "bloom asks for Touch ID whenever you open it and hides your data in the app switcher."
        case .opticID: "bloom asks for Optic ID whenever you open it and hides your data in the app switcher."
        case .passcode: "bloom asks for your passcode whenever you open it and hides your data in the app switcher."
        case .unavailable: "To lock bloom, set a passcode for this iPhone in the Settings app."
        }
    }

    var systemImage: String {
        switch self {
        case .faceID: "faceid"
        case .touchID: "touchid"
        case .opticID: "opticid"
        case .passcode, .unavailable: "lock"
        }
    }
}

/// Locks bloom with Face ID, Touch ID or the device passcode (Apple's LocalAuthentication, all on
/// the device). The switch lives in `UserDefaults`, not in the SwiftData store or the export.
///
/// The cover is a window of its own above everything else, so it also hides sheets (Settings,
/// the day log) and the app switcher snapshot.
@MainActor
@Observable
final class AppLockController {
    private(set) var lock: AppLock
    private(set) var method: AppLockMethod
    private(set) var isAuthenticating = false
    /// Whether the cover hides bloom right now. `AppLockGate` also overlays the cover on the main
    /// window while this is true, so the content is hidden from the first frame even before the
    /// cover window exists.
    private(set) var hidesContent = false

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var coverWindow: UIWindow?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        lock = AppLock(isEnabled: defaults.bool(forKey: SettingsKey.appLockEnabled))
        method = AppLockController.currentMethod()
        hidesContent = lock.hidesContent(isActive: false)
    }

    var isEnabled: Bool { lock.isEnabled }
    var isLocked: Bool { lock.isLocked }

    func scenePhaseChanged(to phase: ScenePhase) {
        switch phase {
        case .active:
            isActive = true
            refreshMethod()
            if lock.becameActive() {
                Task { await unlock() }
            }
        case .background:
            isActive = false
            lock.enteredBackground()
        default:
            isActive = false
        }
        updateCover()
    }

    /// Asks for Face ID or the passcode and removes the cover if it succeeds. A cancel leaves the
    /// cover with its "Unlock" button.
    func unlock() async {
        guard lock.isLocked, !isAuthenticating else { return }
        isAuthenticating = true
        let result = await AppLockController.authenticate(reason: String(localized: "Unlock bloom to see your data."))
        isAuthenticating = false
        switch result {
        case .success:
            lock.unlocked()
        case .noPasscode:
            // The passcode was removed from the iPhone. Nothing can unlock bloom any more, and
            // nothing protects the iPhone either, so the lock turns itself off.
            store(enabled: false)
        case .interrupted:
            // The system ended the prompt (bloom went to the background, a call came in). That
            // is not the user's cancel: ask again, now if bloom is already back.
            lock.askAgain()
            if isActive, lock.becameActive() {
                Task { await unlock() }
            }
        case .failed:
            break
        }
        refreshMethod()
        updateCover()
    }

    /// The switch in Settings. Both directions need Face ID or the passcode first.
    func setEnabled(_ enabled: Bool) async {
        guard enabled != lock.isEnabled, !isAuthenticating else { return }
        isAuthenticating = true
        let result = await AppLockController.authenticate(reason: String(localized: "Confirm to change the app lock."))
        isAuthenticating = false
        switch result {
        case .success:
            store(enabled: enabled)
        case .noPasscode where !enabled:
            // A lock without a passcode protects nothing; let it be turned off.
            store(enabled: false)
        case .noPasscode, .interrupted, .failed:
            break
        }
        refreshMethod()
        updateCover()
    }

    func refreshMethod() {
        method = AppLockController.currentMethod()
    }

    private func store(enabled: Bool) {
        lock.setEnabled(enabled)
        defaults.set(enabled, forKey: SettingsKey.appLockEnabled)
    }

    // MARK: - Authentication

    private enum AuthenticationResult: Sendable {
        case success
        case failed
        /// The system or the app ended the prompt, not the user.
        case interrupted
        case noPasscode
    }

    /// `deviceOwnerAuthentication`: Face ID or Touch ID, falling back to the device passcode.
    private nonisolated static func authenticate(reason: String) async -> AuthenticationResult {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            let noPasscode = error?.domain == LAErrorDomain && error?.code == LAError.Code.passcodeNotSet.rawValue
            return noPasscode ? .noPasscode : .failed
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) ? .success : .failed
        } catch let error as LAError where error.code == .systemCancel || error.code == .appCancel {
            return .interrupted
        } catch {
            return .failed
        }
    }

    private nonisolated static func currentMethod() -> AppLockMethod {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return .unavailable }
        // Hardware without an enrolled face or finger still reports its biometry type, but
        // unlocks with the passcode.
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return .passcode }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        default: return .passcode
        }
    }

    // MARK: - Cover

    private func updateCover() {
        hidesContent = lock.hidesContent(isActive: isActive, confirmingChange: isAuthenticating && !lock.isLocked)
        if hidesContent {
            showCover()
        } else {
            hideCover()
        }
    }

    /// The scene bloom is showing. A scene can be disconnected in the background and replaced by
    /// a new one, so this is looked up every time instead of kept.
    private var currentScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
            ?? scenes.first
    }

    private func showCover() {
        guard let scene = currentScene else { return }
        if let coverWindow, coverWindow.windowScene !== scene {
            coverWindow.isHidden = true
            self.coverWindow = nil
        }
        let window: UIWindow
        if let coverWindow {
            window = coverWindow
        } else {
            window = UIWindow(windowScene: scene)
            window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
            window.rootViewController = UIHostingController(rootView: LockCoverView(controller: self))
            // VoiceOver stays on the cover instead of reading the app windows behind it.
            window.accessibilityViewIsModal = true
            coverWindow = window
        }
        guard window.isHidden else { return }
        // Not `makeKeyAndVisible()`: the cover takes no text input, and taking key status would
        // drop the keyboard of a field in a sheet behind it.
        window.isHidden = false
        UIAccessibility.post(notification: .screenChanged, argument: window.rootViewController?.view)
    }

    private func hideCover() {
        guard let coverWindow, !coverWindow.isHidden else { return }
        coverWindow.isHidden = true
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }
}

/// Connects the app lock to the scene: locks in the background, covers the app while it is
/// inactive and asks for Face ID when it comes back.
struct AppLockGate: ViewModifier {
    let controller: AppLockController
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .overlay {
                // Covers the main window from the first frame; the cover window above it also
                // hides sheets and alerts.
                if controller.hidesContent {
                    LockCoverView(controller: controller)
                        .ignoresSafeArea()
                }
            }
            .environment(controller)
            .onChange(of: scenePhase, initial: true) { _, phase in
                controller.scenePhaseChanged(to: phase)
            }
    }
}
