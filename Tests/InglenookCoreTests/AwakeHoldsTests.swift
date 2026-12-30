import Testing
@testable import InglenookCore

@Suite("Keeping the screen on")
struct AwakeHoldsTests {
    @Test func theBoardHoldsItAgainAfterATabChange() {
        var holds = AwakeHolds()
        holds.board(keepOn: true, onScreen: true)
        #expect(holds.keepsAwake)
        // Another tab: the Board lets go.
        holds.board(keepOn: true, onScreen: false)
        #expect(!holds.keepsAwake)
        // Back on the Board, with Keep screen on still on: held again.
        holds.board(keepOn: true, onScreen: true)
        #expect(holds.keepsAwake)
        holds.board(keepOn: false, onScreen: true)
        #expect(!holds.keepsAwake)
    }

    @Test func oneEndingNeverLetsTheScreenSleepUnderAnother() {
        var holds = AwakeHolds()
        holds.board(keepOn: true, onScreen: true)
        holds.hold(.call)
        holds.release(.call)
        #expect(holds.keepsAwake)
        holds.hold(.sitting)
        holds.board(keepOn: false, onScreen: true)
        #expect(holds.keepsAwake)
        holds.release(.sitting)
        #expect(!holds.keepsAwake)
    }

    /// Putting the Board up as a screen takes the Board away, which lets go of its own hold and no other.
    @Test func theDockedBoardHasAHoldOfItsOwn() {
        var holds = AwakeHolds()
        holds.board(keepOn: true, onScreen: true)
        holds.hold(.docked)
        holds.board(keepOn: true, onScreen: false)
        #expect(holds.keepsAwake)
        holds.release(.docked)
        #expect(!holds.keepsAwake)
    }

    /// The Board is for whoever is in the room, so nobody's yes counts there. A conversation or a session is one person's.
    @Test func onlyTheBoardIsForTheRoom() {
        var holds = AwakeHolds()
        for holder in [AwakeHolds.Holder.call, .sitting, .story] { holds.hold(holder) }
        #expect(!holds.isForTheRoom)
        holds.board(keepOn: true, onScreen: true)
        #expect(holds.isForTheRoom)
        // Another tab, or Keep screen on switched off.
        holds.board(keepOn: true, onScreen: false)
        #expect(!holds.isForTheRoom)
        holds.hold(.docked)
        #expect(holds.isForTheRoom)
    }
}
