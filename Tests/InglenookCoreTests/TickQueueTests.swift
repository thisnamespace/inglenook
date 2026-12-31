import Foundation
import Testing
@testable import InglenookCore

/// Ticking off shows at once, stays a moment, then leaves with Undo; Reminders is written after.
/// Invented reminders only.
@Suite("Ticking off")
struct TickQueueTests {
    let bins = FamilyReminder(id: "r1", title: "Bins out", listID: "l", repeats: .weekly)
    let milk = FamilyReminder(id: "r2", title: "Buy milk", listID: "l")
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aTickStaysAMomentThenLeavesWithUndo() {
        var queue = TickQueue()
        queue.tick(bins, at: start)
        #expect(queue.isTicked("r1"))
        #expect(queue.listed([bins, milk], now: start.addingTimeInterval(0.5)).map(\.id) == ["r1", "r2"])
        #expect(queue.undoable(now: start.addingTimeInterval(0.5)) == nil)
        let later = start.addingTimeInterval(TickQueue.leaveAfter)
        #expect(queue.listed([bins, milk], now: later).map(\.id) == ["r2"])
        #expect(queue.undoable(now: later).map(TickQueue.line) == "Done: Bins out")
    }

    @Test func undoMeansNothingIsWritten() {
        var queue = TickQueue()
        queue.tick(bins, at: start)
        let undone = queue.undo("r1")
        #expect(undone)
        #expect(!queue.isTicked("r1"))
        let due = queue.due(now: start.addingTimeInterval(TickQueue.undoFor))
        #expect(due.isEmpty)
        #expect(queue.listed([bins], now: start.addingTimeInterval(2)).map(\.id) == ["r1"])
    }

    @Test func itIsWrittenOnceUndoHasHadItsTime() {
        var queue = TickQueue()
        queue.tick(bins, at: start)
        queue.tick(milk, at: start.addingTimeInterval(3))
        // Ticking again while it waits changes nothing.
        queue.tick(bins, at: start.addingTimeInterval(1))
        #expect(queue.ticks.count == 2)
        let early = queue.due(now: start.addingTimeInterval(TickQueue.undoFor - 0.1))
        #expect(early.isEmpty)
        let due = queue.due(now: start.addingTimeInterval(TickQueue.undoFor))
        #expect(due.map(\.id) == ["r1"])
        // Still out of the list until Reminders is read again with it ticked.
        #expect(queue.listed([bins], now: start.addingTimeInterval(TickQueue.undoFor)).isEmpty)
        queue.written("r1")
        #expect(queue.ticks.map(\.id) == ["r2"])
        // As Inglenook locks, whatever is waiting is written.
        let rest = queue.all()
        #expect(rest.map(\.id) == ["r2"])
        #expect(queue.ticks.isEmpty)
    }

    @Test func undoCanBeOfferedForLonger() {
        #expect(TickQueue().undoLasts == TickQueue.undoFor)
        var queue = TickQueue(undoLasts: 20)
        queue.tick(bins, at: start)
        let early = queue.due(now: start.addingTimeInterval(19)), late = queue.due(now: start.addingTimeInterval(20))
        #expect(early.isEmpty)
        #expect(late.map(\.id) == ["r1"])
        #expect(queue.undoable(now: start.addingTimeInterval(19))?.id == "r1")
    }
}
