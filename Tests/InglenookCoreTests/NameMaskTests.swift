import Foundation
import Testing
@testable import InglenookCore

/// A cloud brain is sent labels such as "Child B" in place of family names, unless Profiles is
/// shown to it at Everything on the user's own key (rule 8). Invented names only (rule 7).
@Suite("Names go to a cloud brain as labels")
struct NameMaskTests {
    let book = ProfileBook(people: [
        FamilyProfile(name: "Priya", stage: .adult),
        FamilyProfile(name: "Ottilie", stage: .child),
        FamilyProfile(name: "May", stage: .child)
    ])

    private func policy(profiles access: AccessLevel = .read, sees: CloudVisibility) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: access, cloudVisibility: sees), for: .profiles)
        return policy
    }

    @Test func namesBecomeTheProfilesLabels() {
        let mask = NameMask(profiles: book, people: ["Ottilie", "Grandad Tom"])
        let sent = mask.masking("Is Ottilie's swimming before Priya gets home? Ask Grandad Tom.")
        #expect(sent == "Is Child B's swimming before Adult A gets home? Ask Person D.")
        #expect(!sent.contains("Ottilie") && !sent.contains("Priya") && !sent.contains("Tom"))
    }

    @Test func aNameThatIsAlsoAWordIsSwappedOnlyWithACapital() {
        let mask = NameMask(profiles: book)
        #expect(mask.masking("You may add it. May has swimming, and MAY too.") == "You may add it. Child C has swimming, and Child C too.")
        // Part of a longer word is left alone.
        #expect(mask.masking("Maybe Mayfield") == "Maybe Mayfield")
    }

    /// "Zoe" is what most people type for Zoë, and the same letter can be written in two ways.
    @Test func aNameIsSwappedWithOrWithoutItsAccents() {
        let accented = NameMask(profiles: ProfileBook(people: [FamilyProfile(name: "Zoë", stage: .child), FamilyProfile(name: "Rene", stage: .adult)]))
        #expect(accented.masking("Zoe's café, ZOE, zoë and Zoe\u{308} 🍰 with René.") == "Child A's café, Child A, Child A and Child A 🍰 with Adult B.")
        // Longer words are left alone, accents and all.
        #expect(accented.masking("A Zoëtrope 👨‍👩‍👧 at the café") == "A Zoëtrope 👨‍👩‍👧 at the café")
        #expect(accented.unmasking("Child A has a naïve café") == "Zoë has a naïve café")
        #expect(accented.labels(putIn: ["Zoe"]) == ["Child A"])
    }

    @Test func labelsComeBackAsNamesWhateverTheirCase() {
        let mask = NameMask(profiles: book, people: ["Grandad Tom"])
        #expect(mask.unmasking("child b swims at 5, then Adult A collects Person D.") == "Ottilie swims at 5, then Priya collects Grandad Tom.")
        let action = ProposedAction(tool: "calendar.create", arguments: ["title": "Child B's party", "start": "2027-01-09T14:00"])
        #expect(mask.unmasking(action).arguments == ["title": "Ottilie's party", "start": "2027-01-09T14:00"])
        #expect(mask.unmasking(mask.masking("Priya and Ottilie")) == "Priya and Ottilie")
    }

    @Test func aLabelPutInIsNeverReadAgainAsAName() {
        // Someone called "Child" would otherwise turn "Child B" into a label inside a label.
        let odd = ProfileBook(people: [FamilyProfile(name: "Rowan", stage: .child), FamilyProfile(name: "Child", stage: .adult)])
        let mask = NameMask(profiles: odd)
        #expect(mask.masking("Rowan and Child") == "Child A and Adult B")
        #expect(mask.unmasking("Child A and Adult B") == "Rowan and Child")
    }

    @Test func onlyEverythingOnYourOwnKeySendsNames() {
        let everything = policy(sees: .full)
        // Names go only to Claude, ChatGPT or Gemini on the user's key, with Profiles at Everything.
        for kind in BrainKind.allCases {
            let swapped = NameMask.namesAreSwapped(for: kind, policy: everything)
            #expect(swapped == (kind.leavesDevice && !kind.usesYourKey), "\(kind)")
            #expect(swapped == (everything.cloudVisibility(for: .profiles, yourKey: kind.usesYourKey) < .full && kind.leavesDevice))
        }
        // Anything less, or Profiles off, and every brain off the device gets labels.
        for grant in [policy(sees: .summary), policy(sees: .none), policy(profiles: .off, sees: .full), AccessPolicy()] {
            for kind in BrainKind.allCases {
                #expect(NameMask.namesAreSwapped(for: kind, policy: grant) == kind.leavesDevice)
            }
        }
        // Apple's on-device brain never leaves the device, so it is sent the names.
        #expect(NameMask.forBrain(.onDevice, policy: AccessPolicy(), profiles: book, people: []) == nil)
        #expect(NameMask.forBrain(.claude, policy: everything, profiles: book, people: []) == nil)
        #expect(NameMask.forBrain(.ollama, policy: everything, profiles: book, people: []) != nil)
    }

    @Test func theKeptThreadHoldsLabelsAndShowsNames() throws {
        var conversation = Conversation()
        conversation.record(question: "When is Ottilie's party?", reply: "Ottilie's party is on Saturday.",
                            brain: .claude, policy: AccessPolicy())
        let waiting = KeptPending(id: UUID(), action: ProposedAction(tool: "reminders.create", arguments: ["title": "Present for Ottilie"]),
                                  summary: "Add a reminder: Present for Ottilie", proposer: .cloudBrain)
        let thread = KeptThread(touchedAt: Date(timeIntervalSince1970: 1_800_000_000), conversation: conversation,
                                exchanges: [KeptExchange(question: "When is Ottilie's party?", reply: "Ottilie's party is on Saturday.",
                                                         done: ["Reminded Priya"])],
                                pending: [waiting])
        let kept = thread.labelled(with: NameMask(profiles: book))
        let json = String(decoding: try JSONEncoder().encode(kept.conversation), as: UTF8.self)
            + String(decoding: try JSONEncoder().encode(kept.exchanges), as: UTF8.self)
            + String(decoding: try JSONEncoder().encode(kept.pending), as: UTF8.self)
        #expect(!json.contains("Ottilie") && !json.contains("Priya"))
        #expect(kept.conversation.history(brain: .claude, policy: AccessPolicy()).first?.text == "When is Child B's party?")

        // Through the vault's coding and back, then shown with the names.
        let back = try JSONDecoder().decode(KeptThread.self, from: JSONEncoder().encode(kept)).named()
        #expect(back.exchanges == thread.exchanges)
        #expect(back.conversation == thread.conversation)
        #expect(back.pending.first?.summary == waiting.summary)
        #expect(back.pending.first?.action.arguments == waiting.action.arguments)
        #expect(back.names == nil)
    }
}

extension NameMaskTests {
    /// What Inglenook knows lists the kept conversation by its first question, with the names.
    @Test func theListingInSettingsShowsNames() {
        let thread = KeptThread(touchedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                exchanges: [KeptExchange(question: "When is Ottilie's party?", reply: "On Saturday.")])
        let kept = thread.labelled(with: NameMask(profiles: book))
        #expect(kept.listings.first?.contains("Child B") == true)
        #expect(kept.named().listings == thread.listings)
    }
}
