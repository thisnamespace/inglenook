import Foundation
import Testing
@testable import InglenookCore

/// Ticking photos of a burst to move, as in Photos' Select mode.
@Suite("Photo set choice")
struct PhotoSetChoiceTests {
    let pick = PhotoFacts(id: "pick", created: nil, burstID: "b", isBurstUserPick: true)
    let second = PhotoFacts(id: "second", created: nil, burstID: "b")
    let third = PhotoFacts(id: "third", created: nil, burstID: "b")
    let favourite = PhotoFacts(id: "fav", created: nil, isFavourite: true, burstID: "b")
    let hidden = PhotoFacts(id: "hidden", created: nil, isHidden: true, burstID: "b")

    var set: [PhotoFacts] { [pick, second, third] }

    @Test func tickingAndUnticking() {
        let one = PhotoSetChoice.toggled(second, in: ["elsewhere"], set: set)
        #expect(one == ["elsewhere", "second"])
        #expect(PhotoSetChoice.toggled(second, in: one, set: set) == ["elsewhere"])
    }

    @Test func theLastPhotoOfASetStays() {
        let two: Set<String> = ["second", "third"]
        #expect(PhotoSetChoice.toggled(pick, in: two, set: set) == two)
        #expect(!PhotoSetChoice.canTick(pick, in: two, set: set))
        #expect(PhotoSetChoice.canTick(second, in: two, set: set))
    }

    @Test func favouritesAndHiddenPhotosCantBeTicked() {
        let all = [pick, favourite, hidden]
        #expect(PhotoSetChoice.toggled(favourite, in: [], set: all).isEmpty)
        #expect(PhotoSetChoice.toggled(hidden, in: [], set: all).isEmpty)
        #expect(!PhotoSetChoice.canTick(favourite, in: [], set: all))
        // With a favourite staying, every other photo may go.
        #expect(PhotoSetChoice.toggled(pick, in: [], set: all) == ["pick"])
    }

    @Test func theLabelCountsTicks() {
        #expect(PhotoSetChoice.selectedLabel(["pick", "elsewhere"], of: set) == "1 of 3 selected")
    }
}
