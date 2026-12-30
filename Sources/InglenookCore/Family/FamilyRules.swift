import Foundation

// The rules for the family channel (docs/plans/family.md, sections 2 and 5): what may be shared,
// who may approve a device, what happens when someone leaves, how conflicts settle, and that a
// request from another phone is only ever a proposal. Plain functions, so the tests prove them.

public enum FamilyRuleDecision: Sendable, Equatable {
    case allowed
    case refused(String)
}

public enum FamilyRules {
    // MARK: What may be shared

    /// Everything someone might try to send to the family.
    public enum Content: String, Sendable, CaseIterable {
        // The first set to share.
        case member, personTag, choreAssignee, sharedFact, request
        /// Added to the first set with Michael's yes (26 Dec 2026): the answer to a request,
        /// children's stars, a child's collection once it is switched on, and who an event is for.
        case requestAnswer, starAward, childCollection, eventOwner
        /// Shared meals (Michael, 26 Dec 2026): recipes, the week of meals and who eats elsewhere.
        case recipe, meal, eatsElsewhere
        /// The organiser's voice, as a recipe (Michael, 27 Dec 2026, question 89).
        case voicePick
        /// A voice made from someone's recording. Never.
        case recordedVoice
        /// A conversation's answered turns, after the user has seen what they name (Michael, 27 Dec 2026,
        /// question 88).
        case conversation
        /// One of the family's settings, from the closed list in `FamilySettingKey` (Michael, 29 Dec 2026).
        case familySetting
        /// A child's stickers, theme and path to a reward, and stickers drawn for the family (Michael, 29 Dec 2026).
        case childStickers
        /// Something to do together, how many times and by when, and the days it was done (health plan, H5, 28 Dec
        /// 2026). Never a health figure, or that a workout offered the tick.
        case familyAim
        /// A child's firsts and questions to ask, between the parents (Michael, 30 Dec 2026). Never one marked Just
        /// me, a question for the doctor, or anything with a health detail in it.
        case childFirsts
        /// A child's story between the parents, and one an adult chooses to share of themselves or the family (Michael,
        /// 30 Dec 2026). Words and days only: never a picture, nothing marked Just me, and no health detail.
        case story
        /// An AI key made for the family and entered once for it, and each phone's total spent on it this month (Michael,
        /// 26 and 30 Dec 2026). Never a person's own key, which is `brainKey`.
        case familyAIKey
        /// A chat both adults write in (Michael, 26 and 30 Dec 2026): their words, options, and what each thinks of them.
        /// Never a gift idea for someone in it, a health detail, a security code or anything marked Only me.
        case familyChat
        /// When you are busy, with no title, place or calendar (`BusyTime`).
        case busyTime
        // Never, or not in version 1.
        case personalMemory, calendarContents, reminderContents, mail, photos
        case privateKey, accessPolicy, brainKey, skill
        /// A token, a password or an address with one inside it. Never.
        case signIn
        case giftIdeas
        /// What you bought for someone's collection.
        case collectionBought
        /// Never (Michael, 26 Dec 2026): a profile and what is in it, ages, health details,
        /// anything learned from an email, and anything marked Only me.
        case profile, allergies, age, health, fromEmail, onlyMe
        /// An adult's steps and goal. Never here: they go straight to the other adult's phone or through the home,
        /// sealed, and never through iCloud (`StepsTogether`; Michael's decision, 30 Dec 2026).
        case steps
    }

    /// What an item is, for `mayShare`.
    public static func content(of kind: FamilyItemKind) -> Content {
        switch kind {
        case .member: .member
        case .personTag: .personTag
        case .chore: .choreAssignee
        case .fact: .sharedFact
        case .request: .request
        case .answer: .requestAnswer
        case .star: .starAward
        case .collection: .childCollection
        case .eventOwner: .eventOwner
        case .recipe: .recipe
        case .meal: .meal
        case .eatsElsewhere: .eatsElsewhere
        case .voicePick: .voicePick
        case .conversation: .conversation
        case .familySetting: .familySetting
        case .stickers: .childStickers
        case .aims: .familyAim
        case .firsts: .childFirsts
        case .stories: .story
        case .aiKey: .familyAIKey
        case .chat: .familyChat
        }
    }

    /// Who wants to share it.
    public enum Sharer: Sendable, Equatable {
        /// The user, with a tap.
        case user
        /// A brain, a skill or an AI app on the Mac.
        case assistant
    }

    /// The same, for one thing that may be marked Only me: a mark wins over everything else. The
    /// reason is said on this phone only, and never sent.
    public static func mayShare(_ content: Content, by sharer: Sharer, onlyMe: Bool) -> FamilyRuleDecision {
        onlyMe ? .refused("This is marked Only me, so it stays on this phone.") : mayShare(content, by: sharer)
    }

    /// Only the first set leaves the phone, and only when the user shares it. Personal memory
    /// never does: a fact reaches the family only when the user marks it shared.
    public static func mayShare(_ content: Content, by sharer: Sharer) -> FamilyRuleDecision {
        switch content {
        case .personalMemory:
            return .refused("Personal memory stays on this phone. Mark a fact as shared to send it.")
        case .calendarContents, .reminderContents:
            return .refused("Shared calendars and lists reach your family through iCloud already. Inglenook doesn't copy them.")
        case .mail, .photos:
            return .refused("Mail and photos are never shared with your family through Inglenook.")
        case .privateKey, .accessPolicy, .brainKey:
            return .refused("Keys, and what you let each source and AI do, stay on this phone.")
        case .signIn:
            return .refused("Tokens, passwords and sign-ins stay on this phone.")
        case .skill:
            return .refused("Sharing skills comes in a later version.")
        case .giftIdeas:
            // A gift is a surprise, so gift ideas are yours alone (Michael's decision of 26 Dec 2026).
            return .refused("Gift ideas are yours alone. They're never shared with your family.")
        case .collectionBought:
            // A present is a surprise (Michael's decision of 26 Dec 2026).
            return .refused("What you've bought is yours alone. It's never shared with your family.")
        case .profile, .allergies, .age:
            // Each adult keeps their own profiles, so allergies are added on each phone.
            return .refused("Profiles, allergies and ages stay on this phone. Each adult adds them on their own.")
        case .health:
            // Apple limits health information in iCloud, and Inglenook keeps to that.
            return .refused("Health details are never shared through iCloud.")
        case .steps:
            return .refused("Steps never go through iCloud. They go straight to the other phone, or through your home.")
        case .fromEmail:
            return .refused("Anything from your email stays on this phone.")
        case .onlyMe:
            return .refused("This is marked Only me, so it stays on this phone.")
        case .recordedVoice:
            return .refused(FamilyVoiceWords.recorded)
        case .busyTime:
            // The user's switch decides (`OnlyMe.showsBusy`), never a brain.
            return sharer == .user ? .allowed : .refused("Only you can share with your family.")
        case .member, .personTag, .choreAssignee, .sharedFact, .request,
             .requestAnswer, .starAward, .childCollection, .eventOwner, .recipe, .meal, .eatsElsewhere, .voicePick, .conversation, .familySetting, .childStickers, .familyAim, .childFirsts, .story, .familyAIKey, .familyChat:
            // Sharing leaves the house, so it always takes the user's tap (rule 4).
            return sharer == .user ? .allowed : .refused("Only you can share with your family.")
        }
    }

    // MARK: Joining

    public enum Role: String, Sendable, Codable, CaseIterable {
        case adult
        case child
    }

    /// Any approved device may approve a new one, once both people have compared the safety
    /// code. Only an adult joins with a device: a child is added by an adult, with no device, and
    /// is never sent an invite or a safety code.
    public static func mayApprove(joining device: UUID, role: Role, by approver: UUID,
                                  approvedDevices: Set<UUID>, removedDevices: Set<UUID>,
                                  safetyCodeCompared: Bool) -> FamilyRuleDecision {
        guard role == .adult else { return .refused(childrenHaveNoDevice) }
        guard approvedDevices.contains(approver) else { return .refused("Only a device already in the family can approve another.") }
        guard approver != device else { return .refused("A device can't approve itself.") }
        guard !approvedDevices.contains(device) else { return .refused("This device is already in the family.") }
        guard !removedDevices.contains(device) else {
            return .refused("This device was removed. It can join again with a new invite and a new key.")
        }
        guard safetyCodeCompared else { return .refused("Compare the safety code on both devices first.") }
        return .allowed
    }

    public static let childrenHaveNoDevice =
        "Children don't join with a phone. Add them once in Family, and they show on every adult's phone."

    /// Whether a "please add this" request may go to this member: an adult in the family other
    /// than the sender. It may be for a child, but a child is never asked.
    public static func mayAsk(_ recipient: FamilyMember?, from sender: UUID) -> FamilyRuleDecision {
        guard let recipient else { return .refused("They're not in the family any more.") }
        guard recipient.role == .adult else { return .refused("Only an adult can be asked. It can be for a child.") }
        guard recipient.id != sender else { return .refused("A request must go to someone else.") }
        return .allowed
    }

    // MARK: Leaving, removal and keys

    public enum MembershipChange: Sendable, Equatable {
        /// A device was approved.
        case deviceApproved(UUID)
        /// An approved device lost its key and made a new one.
        case deviceReplacedKey(UUID)
        /// The organiser removed these devices, one or a whole member's.
        case removed([UUID])
        /// A member left by deleting the share, with their devices.
        case left([UUID])
        /// The organiser stopped the family.
        case organiserStopped
    }

    public enum KeyPlan: Sendable, Equatable {
        /// Keep the epoch; wrap the current key for these devices.
        case wrapCurrent(for: [UUID])
        /// Make a new key in this epoch, wrap it for the devices that stay, and seal every live
        /// item again. Devices that left can't open anything sealed from now on.
        case newEpoch(UInt32, wrapFor: [UUID])
        /// The family has ended for everyone: delete the family cache and keys on each phone.
        case end
    }

    /// What happens to the family key after a change. Anyone leaving, for whatever reason,
    /// moves the family to a new epoch.
    public static func keyPlan(after change: MembershipChange, epoch: UInt32, devices: Set<UUID>) -> KeyPlan {
        switch change {
        case .deviceApproved(let id), .deviceReplacedKey(let id):
            return .wrapCurrent(for: [id])
        case .removed(let gone), .left(let gone):
            let staying = devices.subtracting(gone)
            guard !staying.isEmpty, epoch < .max else { return .end }
            return .newEpoch(epoch + 1, wrapFor: staying.sorted { $0.uuidString < $1.uuidString })
        case .organiserStopped:
            return .end
        }
    }

    /// What the phone that left does. Its personal data stays.
    public struct Departure: Sendable, Equatable {
        public let deleteFamilyItems: Bool
        public let deleteFamilyKeys: Bool
        public let keepPersonalData: Bool
        public let notice: String
    }

    public static let departure = Departure(
        deleteFamilyItems: true, deleteFamilyKeys: true, keepPersonalData: true,
        notice: "You've left the family. Inglenook has deleted what your family shared and the family keys from this phone. Your own calendars, reminders and memory stay. Inglenook can't take back what your family already saw.")

    /// Shown to the organiser before they stop the family.
    public static let stopWarning = "Stopping the family ends it for everyone. Nothing more is shared, and each phone clears what was shared within 30 days. This can't be handed to someone else."

    /// Shown on a phone that was taken out of the family, or whose family was stopped.
    public static let removedNotice = "You're no longer in the family. Inglenook has deleted what your family shared and the family keys from this phone. Your own calendars, reminders, people and memory stay."
    public static let stoppedNotice = "The family has been stopped. Inglenook has deleted what your family shared and the family keys from this phone. Your own calendars, reminders, people and memory stay."

    /// How long a phone keeps what was shared once the family's space in iCloud has gone.
    public static let daysKeptWithoutSpace = 30

    /// Shown while the family's space in iCloud can't be found. iCloud doesn't say whether it was
    /// stopped or this account was taken off it, so this says neither for certain.
    public static let spaceGoneNotice = "The family's space in iCloud has gone, so nothing is being shared. It was stopped, or this phone was taken out of it. What was shared stays here for now. If the space comes back, Inglenook carries on. If it doesn't, Inglenook clears what was shared from this phone after \(daysKeptWithoutSpace) days, or you can clear it now."
    /// Shown once what was shared has been cleared, by itself or with the button.
    public static let spaceClearedNotice = "Inglenook has cleared what your family shared and the family keys from this phone, because the family's space in iCloud has gone. Your own calendars, reminders, people and memory stay."
    /// Shown while iCloud wants to check who this person is.
    public static let verificationNotice = "iCloud needs to check it's you before this phone can reach your family. Open the family's invite again from Messages or Mail and follow what iCloud asks. Nothing has been lost, and what's waiting goes once that's done."
    /// Shown until a new key that leaves someone out has been sent.
    public static let keysWaitingNotice = "The keys haven't changed yet."

    /// Shown before an adult is removed or leaves. Children stay.
    public static let removeWarning = "They'll stop getting anything new, and Inglenook changes the family's keys. What they already saw stays on their phone, and Inglenook can't take it back. The children stay in the family."

    /// Shown before the keys are changed by hand.
    public static let changeKeysNote = "Inglenook makes a new family key and seals everything again with it. Phones that have left can't read anything from now on. What they already saw can't be taken back."

    // MARK: "Please add this" requests

    /// Requests only ask to add. They never delete, complete or send.
    public static let requestTools: Set<String> = ["calendar.create", "reminders.create"]

    /// Checks a request that arrived from another family member's phone. It is checked against
    /// this phone's own grants and always waits for a tap: never `.run` or `.runAndTell`.
    public static func decide(request action: ProposedAction, policy: AccessPolicy) -> ActionDecision {
        guard policy.allows(.read, on: .family) else { return .denied("Family is off") }
        guard requestTools.contains(action.tool) else { return .denied("A family request can't ask for \(action.tool)") }
        return ActionValidator.decide(action, policy: policy, from: .family)
    }

    public enum RequestState: String, Sendable, Codable, CaseIterable {
        case pending, accepted, declined
    }

    /// Requests are append-only. Only the person a request went to can accept or decline it,
    /// and only while it is pending.
    public static func mayMove(_ state: RequestState, to next: RequestState, by actor: UUID, recipient: UUID) -> FamilyRuleDecision {
        guard actor == recipient else { return .refused("Only the person it was sent to can answer it.") }
        guard state == .pending else { return .refused("This request has already been answered.") }
        guard next != .pending else { return .refused("A request can't go back to waiting.") }
        return .allowed
    }
}

/// Settles two versions of one record, as `serverRecordChanged` hands them over. Every phone
/// picks the same winner whichever version it holds.
public enum FamilyMerge {
    /// What each sealed payload carries for this.
    public struct Stamp: Sendable, Equatable {
        public var counter: UInt64
        public var deviceID: UUID
        public var deleted: Bool
        /// The counter of the delete this edit brings back, when its writer had seen that delete.
        public var revivedFrom: UInt64?

        public init(counter: UInt64, deviceID: UUID, deleted: Bool = false, revivedFrom: UInt64? = nil) {
            self.counter = counter
            self.deviceID = deviceID
            self.deleted = deleted
            self.revivedFrom = revivedFrom
        }
    }

    public enum Winner: Sendable, Equatable { case local, server }

    /// A delete beats an edit, unless the edit was made after its writer saw that delete (such as
    /// a chore given to someone again). Otherwise the higher counter wins, and a tie goes to the
    /// higher device id. Identical stamps keep the server's copy.
    public static func resolve(local: Stamp, server: Stamp) -> Winner {
        if local.deleted != server.deleted {
            let (delete, edit) = local.deleted ? (local, server) : (server, local)
            let editWins = edit.revivedFrom.map { $0 >= delete.counter } ?? false
            return (editWins == !local.deleted) ? .local : .server
        }
        if local.counter != server.counter { return local.counter > server.counter ? .local : .server }
        return local.deviceID.uuidString > server.deviceID.uuidString ? .local : .server
    }
}
