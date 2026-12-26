import Foundation
import Testing
@testable import InglenookCore

/// Batch 6: the vault is saved once for a burst of typing, not once for every letter.
@Suite("Coalesced save")
@MainActor
struct CoalescedSaveTests {
    /// Waits up to a second for the count to reach `count`.
    private func wait(for count: Int, in saves: Counter) async {
        for _ in 0..<100 where saves.value < count {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @MainActor final class Counter { var value = 0 }

    @Test("A burst of changes saves once, after the delay")
    func burstSavesOnce() async {
        let saves = Counter()
        let save = CoalescedSave(delay: .milliseconds(50))
        for _ in 0..<20 { save.schedule { saves.value += 1 } }
        #expect(saves.value == 0)
        #expect(save.isPending)
        await wait(for: 1, in: saves)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(saves.value == 1)
        #expect(!save.isPending)
    }

    @Test("The latest action of a burst is the one that runs")
    func latestActionRuns() async {
        let saves = Counter()
        let save = CoalescedSave(delay: .milliseconds(50))
        save.schedule { saves.value += 1 }
        save.schedule { saves.value += 10 }
        await wait(for: 1, in: saves)
        #expect(saves.value == 10)
    }

    @Test("Flush saves at once, and the delay then saves nothing more")
    func flushSavesNow() async {
        let saves = Counter()
        let save = CoalescedSave(delay: .milliseconds(50))
        save.schedule { saves.value += 1 }
        save.flush()
        #expect(saves.value == 1)
        #expect(!save.isPending)
        try? await Task.sleep(for: .milliseconds(150))
        #expect(saves.value == 1)
    }

    @Test("Flush with nothing waiting saves nothing")
    func flushWithNothingWaiting() {
        let saves = Counter()
        let save = CoalescedSave(delay: .milliseconds(50))
        save.flush()
        #expect(saves.value == 0)
    }

    @Test("Cancel drops the waiting save")
    func cancelDrops() async {
        let saves = Counter()
        let save = CoalescedSave(delay: .milliseconds(50))
        save.schedule { saves.value += 1 }
        save.cancel()
        #expect(!save.isPending)
        try? await Task.sleep(for: .milliseconds(150))
        #expect(saves.value == 0)
    }

    @Test("A change after a save starts a new delay")
    func secondBurstSavesAgain() async {
        let saves = Counter()
        let save = CoalescedSave(delay: .milliseconds(30))
        save.schedule { saves.value += 1 }
        await wait(for: 1, in: saves)
        save.schedule { saves.value += 1 }
        await wait(for: 2, in: saves)
        #expect(saves.value == 2)
    }
}
