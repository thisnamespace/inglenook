import Foundation
import Testing
@testable import InglenookCore

/// What each choice in the set-up guide says it gives and risks, checked against what happens.
@Suite("What a choice gives and what it risks")
struct ChoiceEffectsTests {
    private func policy(_ source: ConnectorID, access: AccessLevel = .off, cloud: CloudVisibility = .none) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: access, cloudVisibility: cloud), for: source)
        return policy
    }

    @Test func readOnlyOnlyLooksAndTheValidatorAgrees() {
        for (source, tool) in [(ConnectorID.calendar, "calendar.create"), (.reminders, "reminders.create")] {
            let note = ChoiceNote.access(.read, reminders: source == .reminders, policy: policy(source), brains: [.onDevice])
            #expect(note.effects == [.onlyLooks])
            let action = ProposedAction(tool: tool, arguments: ["title": "Swimming", "start": "2027-01-14T16:00:00Z"])
            guard case .denied = ActionValidator.decide(action, policy: policy(source, access: .read), from: .onDeviceBrain) else {
                Issue.record("\(tool) isn't refused at Read only")
                continue
            }
        }
    }

    @Test func readAndWriteSaysWhatItCanChange() {
        #expect(ChoiceNote.access(.readWrite, reminders: false, policy: policy(.calendar), brains: [.onDevice]).effects == [.changesCalendar])
        #expect(ChoiceNote.access(.readWrite, reminders: true, policy: policy(.reminders), brains: [.onDevice]).effects == [.changesReminders])
    }

    /// "Leaves this device" is said exactly when a brain in use would be sent some of the source.
    @Test func leavesThisDeviceIsSaidWhenABrainWouldBeSentIt() {
        for source in [ConnectorID.calendar, .reminders] {
            for level in [AccessLevel.off, .read, .readWrite] {
                for cloud in CloudVisibility.allCases {
                    for brain in BrainKind.allCases {
                        let policy = policy(source, access: level, cloud: cloud)
                        let note = ChoiceNote.access(level, reminders: source == .reminders, policy: policy, brains: [brain])
                        let sent = level > .off && brain.leavesDevice
                            && policy.cloudVisibility(for: source, yourKey: brain.usesYourKey) > .none
                        #expect(note.effects.contains(.leavesDevice) == sent)
                    }
                }
            }
        }
    }

    @Test func everyBrainOffThisDeviceSaysSoAndTheOneOnItDoesNot() {
        for brain in BrainKind.allCases {
            #expect(brain.note.effects.contains(.leavesDevice) == brain.leavesDevice)
            #expect(!brain.benefitLine.isEmpty)
            if brain.needsAPIKey { #expect(brain.note.risk.contains("you pay")) }
        }
    }

    @Test func noLinePromisesThereIsNoRisk() {
        var notes: [ChoiceNote] = BrainKind.allCases.map(\.note)
        notes += BriefingLevel.allCases.map(ChoiceNote.briefing)
        notes += LockDelay.allCases.map(ChoiceNote.lock)
        for level in [AccessLevel.off, .read, .readWrite] {
            notes += [true, false].map { .access(level, reminders: $0, policy: AccessPolicy(), brains: [.onDevice]) }
        }
        for note in notes {
            #expect(!note.risk.isEmpty)
            #expect(!note.risk.lowercased().contains("no risk"))
            #expect(!note.risk.lowercased().contains("zero risk"))
        }
    }

    /// The set-up guide's place across a lock: the question, and a name typed and not added.
    @Test func theGuideKeepsItsPlace() throws {
        let place = SetUpPlace(step: .reminders, typedName: " ")
        #expect(place.isWorthKeeping)
        #expect(SetUpPlace(step: .welcome, typedName: "Percy").isWorthKeeping)
        #expect(!SetUpPlace(step: .welcome, typedName: "").isWorthKeeping)
        #expect(!SetUpPlace(step: .done, typedName: "").isWorthKeeping)
        let kept = KeptPlace(savedAt: Date(timeIntervalSince1970: 1_800_000_000), setUp: place)
        #expect(!kept.isEmpty)
        #expect(kept.listing.contains("Set-up"))
        let back = try JSONDecoder().decode(KeptPlace.self, from: JSONEncoder().encode(kept))
        #expect(back == kept)
    }

    /// One kept by an earlier version, part-way through the guide on a first run, opens, and waits until the guide is.
    @Test func aPlaceKeptBeforeTheGuideMovedStillOpensIt() throws {
        let older = Data(#"{"step":"briefing","typedName":"Robin"}"#.utf8)
        let place = try JSONDecoder().decode(SetUpPlace.self, from: older)
        #expect(place == SetUpPlace(step: .briefing, typedName: "Robin"))
        #expect(place.isAlone == nil && SetUpPlace(step: .lock, typedName: "", isAlone: true).isAlone == true)

        let then = Date(timeIntervalSince1970: 1_800_000_000), later = then.addingTimeInterval(3600)
        let waiting = KeptPlace(savedAt: then, setUp: place)
        // Locked again with nothing new, then with a question typed: it waits, and no longer than its day.
        #expect(KeptPlace(savedAt: later).keeping(waiting, now: later) == waiting)
        let both = KeptPlace(savedAt: later, askDraft: "What's on?").keeping(waiting, now: later)
        #expect(both?.setUp == place && both?.askDraft == "What's on?" && both?.savedAt == then)
        let newer = SetUpPlace(step: .lock, typedName: "")
        #expect(KeptPlace(savedAt: later, setUp: newer).keeping(waiting, now: later)?.setUp == newer)
    }
}
