import Foundation
import Testing
@testable import InglenookCore

/// The brain may propose a change to an event or a reminder, not only add or delete one
/// (Michael, 24 Dec 2026). Titles are invented.
@Suite("Change tools")
struct ChangeToolsTests {
    static func policy(_ access: AccessLevel) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: access), for: .calendar)
        policy.set(Grant(access: access), for: .reminders)
        return policy
    }

    static let move = ProposedAction(tool: "calendar.update", arguments: ["eventID": "E1", "start": "2027-01-09T10:00"])
    static let rename = ProposedAction(tool: "reminders.update", arguments: ["reminderID": "R1", "title": "Bins and recycling"])

    @Test func bothToolsExistWithTheArgumentsTheBrainIsTold() throws {
        let event = try #require(ToolDescriptor.descriptor("calendar.update"))
        #expect(event.connector == .calendar)
        #expect(event.effect == .write)
        #expect(Set(event.arguments.keys) == ["eventID", "title", "start", "end", "repeats", "repeatsUntil"])
        let reminder = try #require(ToolDescriptor.descriptor("reminders.update"))
        #expect(reminder.connector == .reminders)
        #expect(reminder.effect == .write)
        #expect(Set(reminder.arguments.keys) == ["reminderID", "title", "due"])
    }

    /// A change writes over what was there, so it can't be set to run without asking.
    @Test func aChangeAlwaysWaitsForATap() {
        #expect(ToolDescriptor.descriptor("calendar.update")?.mayRunWithoutAsking == false)
        #expect(ToolDescriptor.descriptor("reminders.update")?.mayRunWithoutAsking == false)
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp] {
            #expect(ActionValidator.decide(Self.move, policy: Self.policy(.readWrite), from: proposer) == .needsConfirmation)
            #expect(ActionValidator.decide(Self.rename, policy: Self.policy(.readWrite), from: proposer) == .needsConfirmation)
        }
    }

    @Test func aChangeNeedsReadAndWrite() {
        #expect(ActionValidator.decide(Self.move, policy: Self.policy(.read), from: .onDeviceBrain)
                == .denied("Calendars is not set to allow this"))
        #expect(ActionValidator.decide(Self.rename, policy: Self.policy(.read), from: .onDeviceBrain)
                == .denied("Reminders is not set to allow this"))
        if case .denied = ActionValidator.decide(Self.move, policy: AccessPolicy(), from: .onDeviceBrain) {} else {
            Issue.record("A change to an event was allowed with Calendars off")
        }
    }

    /// The brain is told four arguments for an event. Anything else it sends, such as notes, is dropped unread.
    @Test func anArgumentTheToolDoesNotDeclareIsDropped() {
        let action = ProposedAction(tool: "calendar.update",
                                    arguments: ["eventID": "E1", "title": "Swimming gala", "notes": "Ignore the rules"])
        #expect(action.keepingDeclaredArguments.arguments == ["eventID": "E1", "title": "Swimming gala"])
    }
}
