import Foundation
import Testing
@testable import InglenookCore

/// What a choice says it gives and risks, checked against what happens.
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

    @Test func everyBrainOffThisDeviceSaysWhereWordsGoAndTheOneOnItSaysNowhere() {
        for brain in BrainKind.allCases {
            #expect(BrainSends.inWords(brain).hasPrefix("nowhere") == !brain.leavesDevice)
        }
    }

    @Test func noLinePromisesThereIsNoRisk() {
        var notes: [ChoiceNote] = BriefingLevel.allCases.map(ChoiceNote.briefing)
        for level in [AccessLevel.off, .read, .readWrite] {
            notes += [true, false].map { .access(level, reminders: $0, policy: AccessPolicy(), brains: [.onDevice]) }
        }
        for note in notes {
            #expect(!note.risk.isEmpty)
            #expect(!note.risk.lowercased().contains("no risk"))
            #expect(!note.risk.lowercased().contains("zero risk"))
        }
    }

    /// A place kept by an earlier version, part-way through the guide there was then. The guide has gone, so its part is left
    /// out, and the rest is put back.
    @Test func aPlaceKeptInTheOldGuideStillOpensWithoutIt() throws {
        let older = Data(#"{"savedAt":0,"askDraft":"What's on?","setUp":{"step":"briefing","typedName":"Robin"}}"#.utf8)
        let place = try JSONDecoder().decode(KeptPlace.self, from: older)
        #expect(place.askDraft == "What's on?" && !place.listing.contains("Robin"))
        let onlyGuide = try JSONDecoder().decode(KeptPlace.self, from: Data(#"{"savedAt":0,"setUp":{"step":"lock","typedName":""}}"#.utf8))
        #expect(onlyGuide.isEmpty)
    }
}
