import Foundation

/// The family as this device holds it, in the vault (stage 3, switched off in this build): its copy
/// of the family's zone and what the user chose to share. Nil on a vault that never joined a
/// family. It belongs to this device, so an encrypted copy never carries it (`Vault.forAnotherDevice`).
///
/// The app starts, joins, syncs and leaves through this, so each step is plain code and tested with
/// a fake iCloud. Every field decodes on its own, so a vault from an older build, or one with a part
/// this build can't read, keeps the rest.
public struct FamilyState: Codable, Sendable, Equatable {
    public var replica: FamilyReplica?
    public var sharing: FamilySharingChoices
    /// Where this phone finds the family. Nil on the organiser's phone, whose family is in its own
    /// iCloud; on anyone else's, the zone the invite opened in their shared database.
    public var zone: FamilyZone?
    /// When a sync last found no connection, or iCloud signed out. Cleared by the next one that works.
    public var lastOffline: Date?
    /// The meal week as it was after the last sync, so the next one finds what changed on this phone
    /// since. Nil until meals are shared, and again once they are switched off (`FamilyMealSharing`).
    public var mealsBaseline: MealBook?
    /// Meals and recipes a brain changed under "Allow and tell me", by record name: they wait for
    /// the user's tap before the family sees them (rule 4).
    public var mealsHeld: Set<String> = []
    /// The family voice offer last answered here, Use this voice or Not now (`FamilyVoiceOffer.id`), so
    /// it isn't offered again until the organiser changes their voice.
    public var voiceAnswered: String?
    /// The sticker records this phone held after the last sync, by name, so the next one knows what was
    /// taken off here. Nil until stickers are shared (`FamilyStickers`).
    public var stickersKnown: Set<String>?
    /// The same for family aims and their days (`FamilyAimSharing`).
    public var aimsKnown: Set<String>?
    /// The same for firsts and questions (`FamilyFirstsSharing`).
    public var firstsKnown: Set<String>?
    /// The same for stories (`FamilyStoriesSharing`).
    public var storiesKnown: Set<String>?
    /// Say on this phone, in fixed words, that there is a new message while Inglenook is locked (`FamilyChatNotice`). Off
    /// to start with, as the chat is, and nothing without it.
    public var chatNotice = false
    /// iCloud has been asked to tell this phone, so it isn't asked again at each sync.
    public var chatNoticeAsked = false
    /// Which settings here came from the family, and which are this phone's own (`FamilySettingsHere`).
    public var settings = FamilySettingsHere()

    public init(replica: FamilyReplica? = nil, sharing: FamilySharingChoices = FamilySharingChoices(),
                zone: FamilyZone? = nil, lastOffline: Date? = nil) {
        self.replica = replica
        self.sharing = sharing
        self.zone = zone
        self.lastOffline = lastOffline
    }

    /// This phone after an encrypted copy is restored here. What the copy lacks wasn't deleted by anyone, so the next sync
    /// starts as when sharing was switched on: nothing is taken back, and what the family has comes in again.
    func afterRestoring() -> FamilyState {
        var next = self
        next.mealsBaseline = nil
        next.mealsHeld = []
        next.stickersKnown = nil
        next.aimsKnown = nil
        next.firstsKnown = nil
        next.storiesKnown = nil
        return next
    }

    enum CodingKeys: String, CodingKey { case replica, sharing, zone, lastOffline, mealsBaseline, mealsHeld, voiceAnswered, settings, stickersKnown, aimsKnown, firstsKnown, storiesKnown, chatNotice, chatNoticeAsked }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        replica = try? c.decodeIfPresent(FamilyReplica.self, forKey: .replica)
        sharing = (try? c.decodeIfPresent(FamilySharingChoices.self, forKey: .sharing)) ?? FamilySharingChoices()
        zone = try? c.decodeIfPresent(FamilyZone.self, forKey: .zone)
        lastOffline = try? c.decodeIfPresent(Date.self, forKey: .lastOffline)
        mealsBaseline = try? c.decodeIfPresent(MealBook.self, forKey: .mealsBaseline)
        mealsHeld = (try? c.decodeIfPresent(Set<String>.self, forKey: .mealsHeld)) ?? []
        stickersKnown = try? c.decodeIfPresent(Set<String>.self, forKey: .stickersKnown)
        aimsKnown = try? c.decodeIfPresent(Set<String>.self, forKey: .aimsKnown)
        firstsKnown = try? c.decodeIfPresent(Set<String>.self, forKey: .firstsKnown)
        storiesKnown = try? c.decodeIfPresent(Set<String>.self, forKey: .storiesKnown)
        voiceAnswered = try? c.decodeIfPresent(String.self, forKey: .voiceAnswered)
        chatNotice = (try? c.decodeIfPresent(Bool.self, forKey: .chatNotice)) ?? false
        chatNoticeAsked = (try? c.decodeIfPresent(Bool.self, forKey: .chatNoticeAsked)) ?? false
        settings = (try? c.decodeIfPresent(FamilySettingsHere.self, forKey: .settings)) ?? FamilySettingsHere()
    }

    /// The replica isn't `Equatable`: two states are the same when they encode the same. Its
    /// dictionaries encode in no fixed order, so the same family read back may count as changed,
    /// which costs only an extra save.
    public static func == (lhs: FamilyState, rhs: FamilyState) -> Bool {
        guard lhs.sharing == rhs.sharing, lhs.zone == rhs.zone, lhs.lastOffline == rhs.lastOffline,
              lhs.mealsBaseline == rhs.mealsBaseline, lhs.mealsHeld == rhs.mealsHeld,
              lhs.voiceAnswered == rhs.voiceAnswered, lhs.settings == rhs.settings, lhs.stickersKnown == rhs.stickersKnown, lhs.aimsKnown == rhs.aimsKnown,
              lhs.firstsKnown == rhs.firstsKnown, lhs.storiesKnown == rhs.storiesKnown, lhs.chatNotice == rhs.chatNotice,
              lhs.chatNoticeAsked == rhs.chatNoticeAsked else { return false }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(lhs.replica)) == (try? encoder.encode(rhs.replica))
    }

    // MARK: Starting and joining

    /// The organiser's phone makes the family. Nothing leaves until the first sync.
    public static func organiser(memberName: String, colour: FamilyColour, deviceName: String,
                                 accountReference: String? = nil, now: Date = Date()) throws -> FamilyState {
        FamilyState(replica: try FamilyReplica.start(memberName: memberName, colour: colour, deviceName: deviceName,
                                                     accountReference: accountReference, now: now))
    }

    /// The other adult's phone, once iOS has accepted the invite: it asks to join after its first sync.
    public static func member(memberName: String, deviceName: String, accountReference: String? = nil,
                              zone: FamilyZone) -> FamilyState {
        FamilyState(replica: FamilyReplica.joining(memberName: memberName, deviceName: deviceName, accountReference: accountReference),
                    zone: zone)
    }

    /// Whether this phone may reach the family's iCloud zone at all: only while the build allows more
    /// than one device and the user has Family switched on. No transport is made otherwise.
    public static func mayUseICloud(policy: AccessPolicy) -> Bool {
        MultiDevice.allows(.family, switchedOn: policy.allows(.read, on: .family))
    }

    // MARK: What the screens show

    public var isOrganiser: Bool { replica?.isOrganiser ?? false }
    public var phase: FamilyReplica.Phase? { replica?.phase }
    public var lastSynced: Date? { replica?.lastSynced }

    /// Whether this is the phone that invites the other adult: the organiser's, once the family is made. Inviting makes the
    /// space in iCloud if it isn't there, so not while the family's own has gone.
    public var isReadyToInvite: Bool { isOrganiser && phase == .member && spaceGoneNotice == nil }

    /// Shown once this phone is out of the family: left, removed or stopped.
    public var endedNotice: String? {
        if case .ended(let notice)? = replica?.phase { return notice }
        return nil
    }

    /// While the family's space in iCloud can't be found: what was shared is still here, and the screen
    /// offers to clear it now (`clearGoneSpace`).
    public var spaceGoneNotice: String? {
        endedNotice == nil && replica?.spaceGoneSince != nil ? FamilyRules.spaceGoneNotice : nil
    }

    /// While iCloud wants to check who this person is.
    public var verificationNotice: String? {
        endedNotice == nil && replica?.needsVerification == true ? FamilyRules.verificationNotice : nil
    }

    /// On the organiser's phone, after someone was removed or left, until the new key has been sent.
    public var keysNotice: String? { replica?.keysNotice }

    /// The code to compare while joining, on the joining phone.
    public var safetyCode: String? { replica?.safetyCode }

    /// "Alex's iPhone wants to join", on any approved phone.
    public var pendingJoins: [FamilyPendingJoin] { replica?.pendingJoins ?? [] }

    /// "Please add this" requests waiting for this phone's adult, checked against this phone's grants.
    /// Each waits for a tap, whatever the grants say (rule 4).
    public func waitingRequests(policy: AccessPolicy) -> [FamilyIncomingRequest] {
        replica?.waitingRequests(policy: policy) ?? []
    }

    /// The request's action, only if it may be confirmed now with the user's tap: checked again
    /// against today's grants, and never one that would run by itself. Nil means don't run it.
    public func actionToConfirm(_ requestID: UUID, policy: AccessPolicy) -> ProposedAction? {
        guard let waiting = waitingRequests(policy: policy).first(where: { $0.id == requestID }) else { return nil }
        guard FamilyRules.decide(request: waiting.action, policy: policy) == .needsConfirmation else { return nil }
        return waiting.action
    }

    // MARK: Syncing and leaving

    /// One sync: anything now marked Only me is taken back first, so it is never sealed or sent,
    /// then pull, settle and push.
    public mutating func sync(over transport: some FamilyTransport, marks: FamilyOnlyMe, now: Date = Date()) async -> FamilySyncReport {
        guard var replica else { return FamilySyncReport() }
        replica.keepBack(marks, now: now)
        // A family started or joined after the switch was set follows it from here.
        replica.setTakesChats(sharing.chat, now: now)
        replica.tidyChats(now: now)
        let report = await FamilySync.run(&replica, over: transport, now: now)
        self.replica = replica
        lastOffline = report.offline ? now : nil
        return report
    }

    /// The user chose to clear what was shared now, because the family's space has gone.
    public mutating func clearGoneSpace() {
        guard spaceGoneNotice != nil else { return }
        replica?.end(FamilyRules.spaceClearedNotice)
    }

    /// At an unlock: clears what was shared once the space has been gone for
    /// `FamilyRules.daysKeptWithoutSpace`. Returns whether it did.
    @discardableResult
    public mutating func clearIfSpaceLongGone(now: Date = Date()) -> Bool {
        guard spaceGoneNotice != nil, replica?.spaceLongGone(at: now) == true else { return false }
        clearGoneSpace()
        return true
    }

    /// Leaves the family. On the organiser's phone this stops it for everyone, so the screen shows
    /// `FamilyRules.stopWarning` first; on anyone else's, `FamilyRules.removeWarning`.
    public mutating func leave(over transport: some FamilyTransport, now: Date = Date()) async throws -> FamilySyncReport {
        guard var replica else { return FamilySyncReport() }
        let report = try await FamilySync.leave(&replica, over: transport, now: now)
        self.replica = replica
        return report
    }
}

/// The family's zone as a member's phone finds it in its shared database: CloudKit's zone name and
/// owner. Opaque ids, never shown.
public struct FamilyZone: Codable, Sendable, Hashable {
    public var zoneName: String
    public var ownerName: String

    public init(zoneName: String, ownerName: String) {
        self.zoneName = zoneName
        self.ownerName = ownerName
    }
}
