import Testing
@testable import InglenookCore

@Suite("Keeping the screen on")
struct AwakeHoldsTests {
    @Test func oneEndingNeverLetsTheScreenSleepUnderAnother() {
        var holds = AwakeHolds()
        #expect(!holds.keepsAwake)
        holds.hold(.docked)
        holds.hold(.call)
        holds.release(.call)
        #expect(holds.keepsAwake)
        holds.hold(.sitting)
        holds.release(.docked)
        #expect(holds.keepsAwake)
        holds.release(.sitting)
        #expect(!holds.keepsAwake)
    }

    /// The Board is for whoever is in the room, so nobody's yes counts there. A conversation or a session is one person's.
    @Test func onlyTheBoardIsForTheRoom() {
        var holds = AwakeHolds()
        for holder in [AwakeHolds.Holder.call, .sitting, .story] { holds.hold(holder) }
        #expect(!holds.isForTheRoom)
        holds.hold(.docked)
        #expect(holds.isForTheRoom)
        holds.release(.docked)
        #expect(!holds.isForTheRoom)
    }
}
