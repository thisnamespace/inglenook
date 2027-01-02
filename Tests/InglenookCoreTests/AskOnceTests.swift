import Foundation
import Testing
@testable import InglenookCore

/// What was said once fills in the next form (agreed 2 Jan 2027). Invented children.
@Suite("Ask once, use everywhere")
struct AskOnceTests {
    static let calendar = SitterSheetTests.calendar
    static let now = SitterSheetTests.now

    @Test func anOnlyChildsStoryIsTheirs() {
        var vault = Vault()
        vault.profiles.people = [SitterSheetTests.robin, SitterSheetTests.juno]
        let wish = vault.newStory(now: Self.now, calendar: Self.calendar)
        #expect(wish.madeBy == SitterSheetTests.juno.id && wish.age == .fiveToSeven && wish.isBedtime)
    }

    /// With two it is still a question, but for an age group they share.
    @Test func withTwoItIsAsked() {
        var vault = Vault()
        let small = FamilyProfile(name: "Percy", stage: .child, birthMonth: 2, birthYear: 2024)
        vault.profiles.people = [small, SitterSheetTests.juno]
        #expect(vault.newStory(now: Self.now, calendar: Self.calendar).madeBy == nil)
        vault.profiles.people = [small, FamilyProfile(name: "Wren", stage: .child, birthMonth: 2, birthYear: 2024)]
        let wish = vault.newStory(now: Self.now, calendar: Self.calendar)
        #expect(wish.madeBy == nil && wish.age == .twoToFour)
    }

    @Test func aSizeAlreadyNotedIsOfferedForSomethingToWear() throws {
        var vault = Vault()
        vault.profiles.people = [SitterSheetTests.juno]
        #expect(vault.giftSize(for: "Juno", what: "a coat") == nil)
        vault.house.clothes.note("age 5 to 6", what: WornSize.clothes, for: SitterSheetTests.juno.id, now: Self.now, calendar: Self.calendar)
        #expect(vault.giftSize(for: " juno ", what: "a coat") == "age 5 to 6")
        #expect(vault.giftSize(for: "Juno", what: "a train set") == nil && vault.giftSize(for: "Ella", what: "a coat") == nil)
    }
}
