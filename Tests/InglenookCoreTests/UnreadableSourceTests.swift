import Foundation
import Testing
@testable import InglenookCore

/// Not read is not free: a source on in Inglenook that iOS or macOS won't let it read is said to
/// be unreadable to every brain and AI app, never passed off as an empty week.
@Suite("Unreadable sources")
struct UnreadableSourceTests {
    func policy(_ visibility: CloudVisibility, access: AccessLevel = .read) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: access, cloudVisibility: visibility), for: .calendar)
        policy.set(Grant(access: access, cloudVisibility: visibility), for: .reminders)
        return policy
    }

    @Test func everyBrainThatMayReadTheSourceIsTold() {
        let note = UnreadableSource.contextItem(.calendar)
        for visibility in [CloudVisibility.none, .summary, .full] {
            for leaves in [false, true] {
                let seen = ContextGate.filter([note], policy: policy(visibility), leavesDevice: leaves, yourKey: false)
                #expect(seen == [note])
            }
        }
        #expect(note.title.contains("never say a day or a week is free"))
    }

    @Test func aSourceOffInInglenookIsNotMentioned() {
        let seen = ContextGate.filter([UnreadableSource.contextItem(.calendar)], policy: policy(.full, access: .off),
                                      leavesDevice: false, yourKey: false)
        #expect(seen.isEmpty)
    }

    @Test func theNoteIsNotLoggedAsSentCalendarData() {
        let event = ContextItem(id: "e1", source: .reminders, title: "Bins out")
        #expect(ContextGate.sources(of: [UnreadableSource.contextItem(.calendar), event]) == [.reminders])
    }

    @Test func theNoteGoesInThePromptAsALine() {
        let lines = PromptBuilder.lines([UnreadableSource.contextItem(.reminders)])
        #expect(lines.count == 1)
        #expect(lines[0].contains("Reminders can't be read"))
    }

    @Test func askSaysWhichSourcesTheSystemRefused() {
        let found = AskSourcesOff.refusedBySystem("Am I free on Thursday?", policy: policy(.full), refused: [.calendar])
        #expect(found == [.calendar])
        #expect(AskSourcesOff.refusedBySystem("Am I free on Thursday?", policy: policy(.full), refused: []).isEmpty)
        // Off in Inglenook is the other note, which offers the switch.
        #expect(AskSourcesOff.refusedBySystem("Am I free on Thursday?", policy: policy(.full, access: .off),
                                              refused: [.calendar]).isEmpty)
    }

    func call(_ snapshot: ConnectorSnapshot, _ tool: String) async throws -> String {
        let line = #"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"\#(tool)","arguments":{}}}"#
        let reply = try #require(await MCPHandler(source: FakeSource(snapshot)).handle(line))
        let json = try #require(try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
        let result = try #require(json["result"] as? [String: Any])
        let content = try #require(result["content"] as? [[String: Any]])
        return content.first?["text"] as? String ?? ""
    }

    @Test func theMacConnectorSaysItCantReadRatherThanNothingOn() async throws {
        let refused = ConnectorSnapshot(enabled: true, policy: policy(.full), unreadable: [.calendar, .reminders])
        let upcoming = try await call(refused, "inglenook_upcoming")
        #expect(upcoming.contains("can't read the family's calendars"))
        #expect(!upcoming.contains("No events"))
        let clashes = try await call(refused, "inglenook_clashes")
        #expect(clashes.contains("can't read the family's calendars"))
        #expect(!clashes.contains("No clashes"))
        let reminders = try await call(refused, "inglenook_reminders")
        #expect(reminders.contains("can't read the family's reminders"))

        let readable = ConnectorSnapshot(enabled: true, policy: policy(.full))
        #expect(try await call(readable, "inglenook_upcoming") == "No events in that period.")
        // Not shared with AI apps still says only that.
        let hidden = ConnectorSnapshot(enabled: true, policy: policy(.none), unreadable: [.calendar])
        #expect(try await call(hidden, "inglenook_upcoming").contains("hasn't shared"))
    }
}
