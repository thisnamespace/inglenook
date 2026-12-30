import Foundation
import Testing
@testable import InglenookCore

@Suite("Sorting into tasks with no brain")
struct TaskSplitterTests {
    @Test func takesARushOfWordsApart() {
        #expect(TaskSplitter.tasks("ring the plumber, Ella's shoes, and I need to book the car's MOT. Oh, don't forget to pay £1,200 for the roof!")
            == ["Ring the plumber", "Ella's shoes", "Book the car's MOT", "Pay £1,200 for the roof"])
        #expect(TaskSplitter.tasks("Buy milk and eggs; see Dr. Patel about Percy\nring Gran.") == ["Buy milk and eggs", "See Dr. Patel about Percy", "Ring Gran"])
        #expect(TaskSplitter.tasks("  \n ,, . ").isEmpty)
    }

    @Test func eachIsThereOnceAndShort() {
        #expect(TaskSplitter.tasks("ring Gran, Ring Gran, RING GRAN") == ["Ring Gran"])
        let long = TaskSplitter.tasks(String(repeating: "word ", count: 200))
        #expect(long.count == 1 && (long.first?.count ?? 0) <= ReminderDraft.maxTitleLength)
        #expect(TaskSplitter.tasks((1...60).map { "Thing \($0)" }.joined(separator: "\n")).count == TaskSplitter.most)
    }

    @Test func stepsAreOneToALine() {
        #expect(TaskSplitter.steps("1. Clear the bench, then sweep\n2) Fill two bags\n- Tip run") == ["Clear the bench, then sweep", "Fill two bags", "Tip run"])
        #expect(TaskSplitter.steps("clear the bench, sweep, tip run") == ["Clear the bench", "Sweep", "Tip run"])
        #expect(TaskSplitter.steps("3 bags to the tip") == ["3 bags to the tip"])
        #expect(TaskSplitter.steps("").isEmpty)
    }
}
