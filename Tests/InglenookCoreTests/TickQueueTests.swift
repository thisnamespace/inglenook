import Foundation
import Testing
@testable import InglenookCore

/// Ticking off shows at once and stays in its place, with Undo; Reminders is written after.
/// Invented reminders only.
@Suite("Ticking off")
struct TickQueueTests {
    let bins = FamilyReminder(id: "r1", title: "Bins out", listID: "l", repeats: .weekly)
    let milk = FamilyReminder(id: "r2", title: "Buy milk", listID: "l")
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aTickShowsAtOnceAndIsNoLongerCounted() {
        var queue = TickQueue()
        queue.tick(bins, at: start)
        #expect(queue.isTicked("r1") && !queue.isTicked("r2"))
        #expect(queue.stillToDo([bins, milk]).map(\.id) == ["r2"])
        #expect(TickQueue.line(for: bins) == "Done: Bins out")
    }

    @Test func undoMeansNothingIsWritten() {
        var queue = TickQueue()
        queue.tick(bins, at: start)
        let undone = queue.undo("r1")
        #expect(undone)
        #expect(!queue.isTicked("r1"))
        #expect(queue.wait(now: start) == nil)
        let due = queue.due(now: start.addingTimeInterval(TickQueue.undoFor))
        #expect(due.isEmpty)
        #expect(queue.stillToDo([bins]).map(\.id) == ["r1"])
    }

    /// One after another down a list: nothing moves until the last has had its Undo time, then all of it at once.
    @Test func ticksAreWrittenTogetherOnceTheNewestHasHadItsTime() {
        var queue = TickQueue()
        queue.tick(bins, at: start)
        queue.tick(milk, at: start.addingTimeInterval(3))
        // Ticking again while it waits changes nothing.
        queue.tick(bins, at: start.addingTimeInterval(4))
        #expect(queue.ticks.count == 2)
        #expect(queue.wait(now: start.addingTimeInterval(3)) == TickQueue.undoFor)
        let early = queue.due(now: start.addingTimeInterval(TickQueue.undoFor + 2.5))
        #expect(early.isEmpty)
        let end = start.addingTimeInterval(TickQueue.undoFor + 3)
        let due = queue.due(now: end)
        #expect(due.map(\.id) == ["r1", "r2"])
        // Still ticked in its place until Reminders is read again with it done.
        #expect(queue.isTicked("r1"))
        queue.written("r1")
        #expect(queue.ticks.map(\.id) == ["r2"])
        // As Inglenook locks, whatever is waiting is written.
        let rest = queue.all()
        #expect(rest.map(\.id) == ["r2"])
        #expect(queue.ticks.isEmpty)
    }

    @Test func undoCanBeOfferedForLonger() {
        var queue = TickQueue()
        queue.tick(bins, at: start, undoLasts: 20)
        let early = queue.due(now: start.addingTimeInterval(19)), late = queue.due(now: start.addingTimeInterval(20))
        #expect(early.isEmpty)
        #expect(late.map(\.id) == ["r1"])
    }

    @Test func onlyASearchThatFindsNothingSaysNoMatches() {
        #expect(ToDoEmpty.of(hasAny: false, showsAny: false, search: "") == .nothingToDo)
        #expect(ToDoEmpty.of(hasAny: false, showsAny: false, search: "bins") == .nothingToDo)
        #expect(ToDoEmpty.of(hasAny: true, showsAny: false, search: " bins ") == .noMatches("bins"))
        // Nothing was searched for, so nothing failed to match.
        #expect(ToDoEmpty.of(hasAny: true, showsAny: false, search: " ") == nil)
        #expect(ToDoEmpty.of(hasAny: true, showsAny: true, search: "bins") == nil)
    }
}
