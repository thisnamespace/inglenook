import Foundation
import Testing
@testable import InglenookCore

/// Every tap on Home does something, whatever Inglenook may change. Every name is invented (rule 7).
@Suite("A tap on Home")
struct HomeTapTests {
    private static let noon = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(_ title: String, in calendar: String) -> FamilyEvent {
        FamilyEvent(id: title, title: title, start: Self.noon, end: Self.noon.addingTimeInterval(3_600), isAllDay: false, calendarID: calendar)
    }

    @Test func aToDoOpensToDoWhereRemindersAreOnlyRead() {
        #expect(HomeTap.circle(mayWrite: true) == .tick)
        #expect(HomeTap.circle(mayWrite: false) == .offerWriting)
        #expect(HomeTap.words(mayWrite: true, isDone: false) == .edit)
        #expect(HomeTap.words(mayWrite: true, isDone: true) == .openToDo)
        for isDone in [true, false] { #expect(HomeTap.words(mayWrite: false, isDone: isDone) == .openToDo) }
    }

    @Test func aClashOpensTheOneThatCanBeMoved() {
        let clash = Clash(person: "Ella", first: event("Piano", in: "school"), second: event("Vet", in: "family"))
        let onlySecond = clash.toOpen { $0.calendarID == "family" }
        #expect(onlySecond.title == "Vet")
        let both = clash.toOpen { _ in true }, neither = clash.toOpen { _ in false }
        #expect(both.title == "Piano" && neither.title == "Piano")
    }

    @Test func sitWithMeAlwaysShowsWhileItIsGoing() {
        let going = HomeCard.support(isSitting: true), waiting = HomeCard.support(isSitting: false)
        let never = HomeLayout.standard.choosing(.never, for: going.id)
        for moment in HomeMoment.allCases {
            let deck = HomeJudge.choose([going], choices: never, moment: moment, now: Self.noon)
            #expect(deck.first == [going.id], "\(moment)")
        }
        let still = HomeJudge.choose([waiting], moment: .day, now: Self.noon)
        #expect(still.shown.isEmpty && still.rest == [waiting.id])
    }
}

private extension HomeLayout {
    func choosing(_ choice: HomeChoice, for id: HomeCardID) -> HomeLayout {
        var layout = self
        layout.choose(choice, for: id)
        return layout
    }
}
