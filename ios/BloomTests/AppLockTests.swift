import Testing
@testable import Bloom

struct AppLockTests {
    @Test func offChangesNothing() {
        var lock = AppLock(isEnabled: false)
        #expect(!lock.isLocked)
        #expect(!lock.becameActive())
        lock.enteredBackground()
        #expect(!lock.isLocked)
        #expect(!lock.becameActive())
        #expect(!lock.hidesContent(isActive: true))
        #expect(!lock.hidesContent(isActive: false))
    }

    @Test func coldStartIsLockedAndAsksOnce() {
        var lock = AppLock(isEnabled: true)
        #expect(lock.isLocked)
        #expect(lock.hidesContent(isActive: true))
        #expect(lock.becameActive())
        // Cancelled: the cover stays and waits for the button instead of asking again.
        #expect(!lock.becameActive())
        #expect(lock.isLocked)
        lock.unlocked()
        #expect(!lock.isLocked)
        #expect(!lock.hidesContent(isActive: true))
    }

    @Test func returningFromTheBackgroundLocksAgain() {
        var lock = AppLock(isEnabled: true)
        _ = lock.becameActive()
        lock.unlocked()
        lock.enteredBackground()
        #expect(lock.isLocked)
        #expect(lock.becameActive())
    }

    @Test func inactiveWithoutBackgroundDoesNotLock() {
        var lock = AppLock(isEnabled: true)
        _ = lock.becameActive()
        lock.unlocked()
        // Control Center or the app switcher, then straight back: covered, but not locked.
        #expect(lock.hidesContent(isActive: false))
        #expect(!lock.becameActive())
        #expect(!lock.isLocked)
        #expect(!lock.hidesContent(isActive: true))
    }

    @Test func switchingOnDoesNotLockRightAway() {
        var lock = AppLock(isEnabled: false)
        lock.setEnabled(true)
        #expect(lock.isEnabled)
        #expect(!lock.isLocked)
        #expect(!lock.becameActive())
        // The confirmation prompt makes bloom inactive; it needs no cover.
        #expect(!lock.hidesContent(isActive: false, confirmingChange: true))
        lock.enteredBackground()
        #expect(lock.isLocked)
    }

    @Test func switchingOffUnlocks() {
        var lock = AppLock(isEnabled: true)
        lock.setEnabled(false)
        #expect(!lock.isEnabled)
        #expect(!lock.isLocked)
        #expect(!lock.becameActive())
        #expect(!lock.hidesContent(isActive: false))
    }
}
