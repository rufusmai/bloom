import Foundation

/// When bloom hides its content behind the lock cover. Pure state, so the transitions are tested
/// without LocalAuthentication; `AppLockController` feeds it the scene phases and the results of
/// Face ID or the passcode.
struct AppLock: Equatable, Sendable {
    /// The switch in Settings. Off by default.
    private(set) var isEnabled: Bool
    /// The cover stays up until an authentication succeeds.
    private(set) var isLocked: Bool
    /// Ask for Face ID or the passcode on its own the next time bloom becomes active. Only once
    /// per lock: after a cancel, the cover waits for the "Unlock" button.
    private(set) var asksWhenActive: Bool

    /// The state at a cold start: locked when the switch is on.
    init(isEnabled: Bool) {
        self.isEnabled = isEnabled
        isLocked = isEnabled
        asksWhenActive = isEnabled
    }

    /// bloom went to the background (home screen, another app, screen off).
    mutating func enteredBackground() {
        guard isEnabled else { return }
        isLocked = true
        asksWhenActive = true
    }

    /// bloom became active. Returns whether to ask for authentication now. Coming back from
    /// `inactive` without having been in the background (Control Center, the Face ID prompt
    /// itself) does not lock and does not ask.
    mutating func becameActive() -> Bool {
        guard isLocked, asksWhenActive else { return false }
        asksWhenActive = false
        return true
    }

    /// Face ID or the passcode succeeded.
    mutating func unlocked() {
        isLocked = false
        asksWhenActive = false
    }

    /// The system ended the prompt (not the user): ask again the next time bloom is active.
    mutating func askAgain() {
        asksWhenActive = isLocked
    }

    /// The switch was changed, after a successful authentication. Turning it on does not lock
    /// right away: the user has just proven who they are.
    mutating func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        isLocked = false
        asksWhenActive = false
    }

    /// Whether the cover hides bloom's content. While the lock is on, it also covers an inactive
    /// app, so the app switcher snapshot shows nothing. `confirmingChange` is the prompt for the
    /// switch in Settings, which makes the app inactive but needs no cover.
    func hidesContent(isActive: Bool, confirmingChange: Bool = false) -> Bool {
        guard isEnabled else { return false }
        return isLocked || (!isActive && !confirmingChange)
    }
}
