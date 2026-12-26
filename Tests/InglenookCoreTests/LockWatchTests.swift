import Foundation
import Testing
@testable import InglenookCore

/// Work that waits checks Inglenook didn't lock meanwhile, so a lock can't empty the widget or
/// write over a change with something read before it.
@Suite("Lock watch")
struct LockWatchTests {
    @Test func openWhileNothingLocked() {
        let watch = LockWatch()
        let mark = watch.mark
        #expect(watch.stillOpen(since: mark, unlocked: true))
    }

    @Test func lockedNowIsNotOpen() {
        let watch = LockWatch()
        #expect(!watch.stillOpen(since: watch.mark, unlocked: false))
    }

    /// Locked and unlocked again during the wait: the vault was loaded afresh, so the work stops.
    @Test func aLockAndUnlockDuringTheWaitStillCounts() {
        var watch = LockWatch()
        let mark = watch.mark
        watch.locked()
        #expect(!watch.stillOpen(since: mark, unlocked: true))
        // Work that starts after the unlock goes ahead.
        #expect(watch.stillOpen(since: watch.mark, unlocked: true))
    }
}
