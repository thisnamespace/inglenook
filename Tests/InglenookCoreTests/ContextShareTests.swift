import Foundation
import Testing
@testable import InglenookCore

/// Apple's on-device model holds few items, so each source gets its share, allergies always go,
/// and long notes are cut.
@Suite("Context share")
struct ContextShareTests {
    let events = (1...30).map { ContextItem(id: "E\($0)", source: .calendar, title: "Event \($0)") }
    let reminders = (1...5).map { ContextItem(id: "R\($0)", source: .reminders, title: "Reminder \($0)") }
    let facts = (1...2).map { ContextItem(id: "M\($0)", source: .memory, title: "Fact \($0)") }

    @Test func aBusyCalendarLeavesRoomForTheRest() {
        let fitted = ContextShare.fit(events + reminders + facts, limit: 12)
        #expect(fitted.count == 12)
        #expect(fitted.filter { $0.source == .memory }.count == 2)
        #expect(fitted.filter { $0.source == .reminders }.count == 5)
        // The nearest events, in the order they came.
        #expect(fitted.filter { $0.source == .calendar }.map(\.id) == ["E1", "E2", "E3", "E4", "E5"])
    }

    @Test func alwaysKeepsAllergiesNotesAndNamedItems() {
        let allergy = ContextItem(id: "P1", source: .profiles, title: "Child A, 9. Allergies: peanuts. Likes: climbing")
        let other = ContextItem(id: "P2", source: .profiles, title: "Adult A, 40. Likes: running")
        let note = UnreadableSource.contextItem(.reminders)
        let fitted = ContextShare.fit([note] + events + [other, allergy], limit: 3, keeping: ["E30"])
        let ids = fitted.map(\.id)
        #expect(ids.contains(note.id))
        #expect(ids.contains("P1"))
        #expect(ids.contains("E30"))
        #expect(!ids.contains("P2"))
        #expect(fitted.count == 3)
    }

    @Test func cutsLongNotesButNeverAnAllergy() {
        let long = String(repeating: "Bring the kit and the forms. ", count: 20)
        let event = ContextItem(id: "E1", source: .calendar, title: long, detail: long)
        let allergy = ContextItem(id: "P1", source: .profiles, title: "Child A, 9. Allergies: peanuts, sesame. " + long)
        let fitted = ContextShare.fit([event, allergy], limit: 5)
        #expect((fitted[0].detail?.count ?? 0) <= ContextShare.detailLimit)
        #expect(fitted[0].title.count <= ContextShare.titleLimit)
        #expect(fitted[0].detail?.hasSuffix("\u{2026}") == true)
        #expect(fitted[1].title == allergy.title)
    }
}
