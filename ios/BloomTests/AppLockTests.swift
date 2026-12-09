import Testing
@testable import Bloom

struct AppLockTests {
    @Test func offChangesNothing() {
        var lock = AppLock(isEnabled: false)
        #expect(!lock.isLocked)
        let asks1 = lock.becameActive()
        #expect(!asks1)
        lock.enteredBackground()
        #expect(!lock.isLocked)
        let asks2 = lock.becameActive()
        #expect(!asks2)
        #expect(!lock.hidesContent(isActive: true))
        #expect(!lock.hidesContent(isActive: false))
    }

    @Test func coldStartIsLockedAndAsksOnce() {
        var lock = AppLock(isEnabled: true)
        #expect(lock.isLocked)
        #expect(lock.hidesContent(isActive: true))
        let asks3 = lock.becameActive()
        #expect(asks3)
        // Cancelled: the cover stays and waits for the button instead of asking again.
        let asks4 = lock.becameActive()
        #expect(!asks4)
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
        let asks5 = lock.becameActive()
        #expect(asks5)
    }

    @Test func inactiveWithoutBackgroundDoesNotLock() {
        var lock = AppLock(isEnabled: true)
        _ = lock.becameActive()
        lock.unlocked()
        // Control Center or the app switcher, then straight back: covered, but not locked.
        #expect(lock.hidesContent(isActive: false))
        let asks6 = lock.becameActive()
        #expect(!asks6)
        #expect(!lock.isLocked)
        #expect(!lock.hidesContent(isActive: true))
    }

    @Test func switchingOnDoesNotLockRightAway() {
        var lock = AppLock(isEnabled: false)
        lock.setEnabled(true)
        #expect(lock.isEnabled)
        #expect(!lock.isLocked)
        let asks7 = lock.becameActive()
        #expect(!asks7)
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
        let asks8 = lock.becameActive()
        #expect(!asks8)
        #expect(!lock.hidesContent(isActive: false))
    }

    @Test func aPromptEndedBySystemAsksAgain() {
        var lock = AppLock(isEnabled: true)
        let asked = lock.becameActive()
        #expect(asked)
        // bloom went to the background while Face ID was up; the prompt ended with systemCancel.
        lock.enteredBackground()
        lock.askAgain()
        let asksAgain = lock.becameActive()
        #expect(asksAgain)
        #expect(lock.isLocked)
    }

    @Test func askAgainAfterUnlockDoesNothing() {
        var lock = AppLock(isEnabled: true)
        _ = lock.becameActive()
        lock.unlocked()
        lock.askAgain()
        let asked = lock.becameActive()
        #expect(!asked)
    }
}
