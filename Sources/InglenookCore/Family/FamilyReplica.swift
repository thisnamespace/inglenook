import Foundation

// One phone's copy of the family (docs/plans/family.md, steps 5.4 to 5.7). Plain value code: it seals
// what this phone shares, opens what others shared, settles conflicts with `FamilyMerge`, and plans
// key changes with `FamilyRules`. `FamilySync` moves it over a `FamilyTransport`.
//
// It lives in the vault, and syncs only while Inglenook is unlocked (rule 10). That includes this
// device's private key: the plan put it in the Keychain, but rule 10 keeps everything in the vault
// unless it must be read while locked, and nothing here is.
//
// Offline edits on two phones end up the same: each edit carries a counter and the device id, a
// delete beats an edit made without seeing it, and every phone settles a conflict the same way.

public enum FamilyReplicaError: Error, Equatable, Sendable {
    case refused(String)
    case notReady(String)
}

/// Who shared something, and when: "Shared by Sam, 14 January at 18:02".
public struct FamilyProvenance: Sendable, Hashable {
    public var name: String
    public var at: Date?
}

/// A "please add this" request for this phone's adult, waiting for their tap.
public struct FamilyIncomingRequest: Sendable, Equatable, Identifiable {
    public var request: FamilyRequest
    /// The proposal it becomes. `decision` is never `.run` or `.runAndTell` (rule 4).
    public var action: ProposedAction
    public var decision: ActionDecision
    public var fromName: String
    public var forName: String?
    public var id: UUID { request.id }
}

public struct FamilyReplica: Codable, Sendable {
    public enum Phase: Codable, Sendable, Equatable {
        /// Waiting to be approved: shows the safety code, holds no family key.
        case joining
        case member
        /// Left, removed or stopped. Holds nothing of the family's, only the words to show.
        case ended(String)
    }

    struct Entry: Codable, Sendable {
        var record: FamilyRecord
        var serverTag: String?
        var pending: Bool
        /// The key iCloud's copy is sealed with, as this phone last saw it. Behind the current one,
        /// the item is sealed again and sent, so it gets across a key change whoever changed the key.
        var sealedEpoch: UInt32?
        /// Who signed this copy. Nil for one written here, which is signed as it goes.
        var signature: FamilySignatureKept?

        init(record: FamilyRecord, serverTag: String?, pending: Bool, sealedEpoch: UInt32?, signature: FamilySignatureKept? = nil) {
            self.record = record
            self.serverTag = serverTag
            self.pending = pending
            self.sealedEpoch = sealedEpoch
            self.signature = signature
        }

        enum CodingKeys: String, CodingKey { case record, serverTag, pending, sealedEpoch, signature }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            record = try FamilyRecord.decode(c.decode(Data.self, forKey: .record))
            serverTag = try c.decodeIfPresent(String.self, forKey: .serverTag)
            pending = try c.decode(Bool.self, forKey: .pending)
            // Not there before 28 Dec 2026: sent once more, which changes nothing.
            sealedEpoch = try? c.decodeIfPresent(UInt32.self, forKey: .sealedEpoch)
            signature = try? c.decodeIfPresent(FamilySignatureKept.self, forKey: .signature)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(record.encoded(), forKey: .record)
            try c.encodeIfPresent(serverTag, forKey: .serverTag)
            try c.encode(pending, forKey: .pending)
            try c.encodeIfPresent(sealedEpoch, forKey: .sealedEpoch)
            try c.encodeIfPresent(signature, forKey: .signature)
        }
    }

    static let itemType = FamilyCloudRecord.RecordType.item.rawValue
    /// How many syncs a change of keys waits for a key someone else has claimed and not sent.
    static let claimPatience = 2
    /// The furthest ahead a claim may be. One further can't come from a family's own phones, and
    /// taking it in would leave no epoch to move to.
    static let maxClaimLead: UInt32 = 1_000

    public let deviceID: UUID
    var deviceKeyRaw: Data
    public private(set) var memberID: UUID?
    /// The phone that made the family. Only it can take an adult off the share or stop the family.
    public private(set) var isOrganiser: Bool
    public private(set) var phase: Phase
    /// A joining phone's own names, sealed into its request.
    var joinDetails: FamilyJoinDetails?
    var keys: [UInt32: Data] = [:]
    /// The highest epoch claimed in the zone, so a new key takes the next free one.
    var highestEpoch: UInt32 = 0
    /// Syncs in a row that saw an epoch claimed and its key not there.
    var claimWaits = 0
    /// Approved devices' public keys: from the safety code while joining, then from the members.
    var trusted: [UUID: Data] = [:]
    var removedDevices: Set<UUID> = []
    /// The signing key of every device this phone has known in the family, those that have left included.
    var signers: [UUID: Data] = [:]
    var seenSelf = false
    /// Set while this phone takes itself out, so seeing itself gone doesn't end it before the change is sent.
    var leaving = false
    /// The devices left out of the key this phone last claimed.
    var claimedExcluding: Set<UUID> = []
    var entries: [String: Entry] = [:]
    /// Items this phone can't open yet (no key for their epoch) or can't read (a newer version).
    /// Kept as they came, never deleted, and sealed again when the keys change.
    var held: [String: FamilyCloudRecord] = [:]
    public private(set) var newerVersion: Set<String> = []
    var zoneDeviceKeys: [UUID: Data] = [:]
    var zoneSigningKeys: [UUID: Data] = [:]
    var joinRecords: [UUID: FamilyJoinRequest] = [:]
    var heldKeys: [String: FamilyCloudRecord] = [:]
    /// Plain records to write: epoch claims, wrapped keys, device keys and a join request.
    var outbox: [String: FamilyCloudRecord] = [:]
    var deletions: Set<String> = []
    /// On the organiser's phone: the iCloud account each approved device came in with
    /// (`FamilyShareRules.match`).
    var accounts: [UUID: String] = [:]
    /// The account iCloud says wrote each join request.
    var joinCreators: [UUID: String] = [:]
    /// Devices that went, whose accounts are still to come off the share.
    var leavingShare: Set<UUID> = []
    /// Devices to leave out of the next key. Empty for a change by hand, nil when none is due.
    var rotationExcluding: Set<UUID>?
    /// On the organiser's phone: the devices it has wrapped the key of `vouchedEpoch` for.
    var vouched: Set<UUID> = []
    var vouchedEpoch: UInt32?
    /// When the family's space in iCloud was first found gone. What was shared is kept meanwhile.
    public private(set) var spaceGoneSince: Date?
    /// iCloud wants to check who this person is before it lets this phone reach the share.
    public private(set) var needsVerification = false
    var changeToken: Data?
    /// Meals and recipes changed here that couldn't be shared, by record name: the family's older copy must not replace them.
    var keptHere: Set<String>?
    public private(set) var lastSynced: Date?
    /// Wrong tries at typing a new phone's code (`TypedCode`).
    var codeTries: CodeTries?
    /// Whether this phone keeps the family's chats (`FamilyChatBook`), what hasn't been read in them, and its bell.
    var takesChats = false
    var newInChats: Set<String> = []
    var chatBellDue = false
    var chatBellTag: String?
    /// The family's AI key, where this phone has no copy of it.
    var aiKeyNotHere: AIKeyNotHere?

    // MARK: Starting and joining

    /// The organiser's phone, making the family. Its first key is epoch 1.
    public static func start(memberName: String, colour: FamilyColour, deviceName: String,
                             accountReference: String? = nil, now: Date = Date()) throws -> FamilyReplica {
        let deviceKey = FamilyDeviceKey()
        var replica = FamilyReplica(deviceID: UUID(), deviceKeyRaw: deviceKey.rawRepresentation, isOrganiser: true, phase: .member)
        let key = FamilyKey(epoch: 1)
        replica.keys[1] = key.rawRepresentation
        replica.highestEpoch = 1
        replica.vouchedEpoch = 1
        let device = FamilyDevice(id: replica.deviceID, name: Self.clipped(deviceName, FamilyDevice.maxNameLength), publicKey: deviceKey.publicKey,
                                  signingKey: deviceKey.signingPublicKey)
        let member = FamilyMember(name: Self.clipped(memberName, FamilyMember.maxNameLength), colour: colour, role: .adult,
                                  devices: [device], accountReference: accountReference)
        replica.memberID = member.id
        replica.write(.member(member), now: now)
        let wrapped = try key.wrap(forDevice: replica.deviceID, publicKey: deviceKey.publicKey, by: deviceKey, senderDeviceID: replica.deviceID)
        replica.queue(Self.cloudRecord(wrapped))
        replica.queue(FamilyDeviceKeyRecord(deviceID: replica.deviceID, publicKey: deviceKey.publicKey, signingKey: deviceKey.signingPublicKey).cloudRecord)
        replica.recomputeTrust()
        return replica
    }

    /// A phone that has accepted the invite and is about to ask to join.
    public static func joining(memberName: String, deviceName: String, accountReference: String? = nil) -> FamilyReplica {
        var replica = FamilyReplica(deviceID: UUID(), deviceKeyRaw: FamilyDeviceKey().rawRepresentation, isOrganiser: false, phase: .joining)
        replica.joinDetails = FamilyJoinDetails(memberName: Self.clipped(memberName, FamilyMember.maxNameLength),
                                                deviceName: Self.clipped(deviceName, FamilyDevice.maxNameLength),
                                                accountReference: accountReference)
        return replica
    }

    init(deviceID: UUID, deviceKeyRaw: Data, isOrganiser: Bool, phase: Phase) {
        self.deviceID = deviceID
        self.deviceKeyRaw = deviceKeyRaw
        self.isOrganiser = isOrganiser
        self.phase = phase
    }

    enum CodingKeys: String, CodingKey {
        case deviceID, deviceKeyRaw, memberID, isOrganiser, phase, joinDetails, keys, highestEpoch, claimWaits, trusted, removedDevices
        case seenSelf, leaving, claimedExcluding, entries, held, newerVersion, zoneDeviceKeys, joinRecords, heldKeys, outbox, deletions
        case accounts, joinCreators, leavingShare, rotationExcluding, vouched, vouchedEpoch, spaceGoneSince, needsVerification
        case changeToken, keptHere, lastSynced, codeTries, takesChats, newInChats, chatBellDue, chatBellTag, aiKeyNotHere, signers, zoneSigningKeys
    }

    /// Only what makes this phone who it is has to be there. Everything else decodes on its own, so a
    /// family saved before a field was added opens, and a part this build can't read costs only that
    /// part: the next sync then fetches everything again.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var whole = true
        func values<V: Decodable>(_ key: CodingKeys, _: V.Type) -> [String: V] {
            guard c.contains(key) else { return [:] }
            guard let stored = try? c.decode([String: Lenient<V>].self, forKey: key) else {
                whole = false
                return [:]
            }
            let read = stored.compactMapValues(\.value)
            if read.count < stored.count { whole = false }
            return read
        }
        deviceID = try c.decode(UUID.self, forKey: .deviceID)
        deviceKeyRaw = try c.decode(Data.self, forKey: .deviceKeyRaw)
        isOrganiser = try c.decode(Bool.self, forKey: .isOrganiser)
        let storedKeys = (try? c.decodeIfPresent([UInt32: Data].self, forKey: .keys)) ?? [:]
        keys = storedKeys
        phase = (try? c.decodeIfPresent(Phase.self, forKey: .phase)) ?? (storedKeys.isEmpty ? .joining : .member)
        memberID = try? c.decodeIfPresent(UUID.self, forKey: .memberID)
        joinDetails = try? c.decodeIfPresent(FamilyJoinDetails.self, forKey: .joinDetails)
        highestEpoch = max((try? c.decodeIfPresent(UInt32.self, forKey: .highestEpoch)) ?? 0, storedKeys.keys.max() ?? 0)
        claimWaits = (try? c.decodeIfPresent(Int.self, forKey: .claimWaits)) ?? 0
        trusted = (try? c.decodeIfPresent([UUID: Data].self, forKey: .trusted)) ?? [:]
        removedDevices = (try? c.decodeIfPresent(Set<UUID>.self, forKey: .removedDevices)) ?? []
        seenSelf = (try? c.decodeIfPresent(Bool.self, forKey: .seenSelf)) ?? false
        leaving = (try? c.decodeIfPresent(Bool.self, forKey: .leaving)) ?? false
        claimedExcluding = (try? c.decodeIfPresent(Set<UUID>.self, forKey: .claimedExcluding)) ?? []
        entries = values(.entries, Entry.self)
        held = values(.held, FamilyCloudRecord.self)
        heldKeys = values(.heldKeys, FamilyCloudRecord.self)
        outbox = values(.outbox, FamilyCloudRecord.self)
        newerVersion = (try? c.decodeIfPresent(Set<String>.self, forKey: .newerVersion)) ?? []
        zoneDeviceKeys = (try? c.decodeIfPresent([UUID: Data].self, forKey: .zoneDeviceKeys)) ?? [:]
        signers = (try? c.decodeIfPresent([UUID: Data].self, forKey: .signers)) ?? [:]
        zoneSigningKeys = (try? c.decodeIfPresent([UUID: Data].self, forKey: .zoneSigningKeys)) ?? [:]
        joinRecords = ((try? c.decodeIfPresent([UUID: Lenient<FamilyJoinRequest>].self, forKey: .joinRecords)) ?? [:]).compactMapValues(\.value)
        deletions = (try? c.decodeIfPresent(Set<String>.self, forKey: .deletions)) ?? []
        accounts = (try? c.decodeIfPresent([UUID: String].self, forKey: .accounts)) ?? [:]
        joinCreators = (try? c.decodeIfPresent([UUID: String].self, forKey: .joinCreators)) ?? [:]
        leavingShare = (try? c.decodeIfPresent(Set<UUID>.self, forKey: .leavingShare)) ?? []
        rotationExcluding = try? c.decodeIfPresent(Set<UUID>.self, forKey: .rotationExcluding)
        vouched = (try? c.decodeIfPresent(Set<UUID>.self, forKey: .vouched)) ?? []
        vouchedEpoch = try? c.decodeIfPresent(UInt32.self, forKey: .vouchedEpoch)
        spaceGoneSince = try? c.decodeIfPresent(Date.self, forKey: .spaceGoneSince)
        needsVerification = (try? c.decodeIfPresent(Bool.self, forKey: .needsVerification)) ?? false
        keptHere = try? c.decodeIfPresent(Set<String>.self, forKey: .keptHere)
        lastSynced = try? c.decodeIfPresent(Date.self, forKey: .lastSynced)
        codeTries = try? c.decodeIfPresent(CodeTries.self, forKey: .codeTries)
        takesChats = (try? c.decodeIfPresent(Bool.self, forKey: .takesChats)) ?? false
        newInChats = (try? c.decodeIfPresent(Set<String>.self, forKey: .newInChats)) ?? []
        chatBellDue = (try? c.decodeIfPresent(Bool.self, forKey: .chatBellDue)) ?? false
        chatBellTag = try? c.decodeIfPresent(String.self, forKey: .chatBellTag)
        aiKeyNotHere = try? c.decodeIfPresent(AIKeyNotHere.self, forKey: .aiKeyNotHere)
        // In the family with no key: the next sync reads its wrapped keys again.
        if phase == .member, storedKeys.isEmpty { whole = false }
        if whole {
            changeToken = try? c.decodeIfPresent(Data.self, forKey: .changeToken)
        } else {
            // This phone's own member record may be among what couldn't be read: not finding it before
            // the next fetch doesn't mean this phone was removed.
            seenSelf = false
        }
    }

    func deviceKey() throws -> FamilyDeviceKey { try FamilyDeviceKey(rawRepresentation: deviceKeyRaw) }

    public var publicKey: Data { (try? deviceKey().publicKey) ?? Data() }

    private var identity: Data { FamilyIdentity.of(publicKey: publicKey, signingKey: try? deviceKey().signingPublicKey) }

    /// The code a joining phone shows, once it has read the family's device keys.
    public var safetyCode: String? {
        guard phase == .joining, !zoneDeviceKeys.isEmpty else { return nil }
        return try? FamilySafetyCode.display(for: FamilyIdentity.all(zoneDeviceKeys, signing: zoneSigningKeys) + [identity])
    }

    /// Asks to join: the names sealed to each device the family lists. Needs one sync first.
    public mutating func requestToJoin() throws {
        guard phase == .joining, let details = joinDetails else { throw FamilyReplicaError.notReady("This phone isn't joining a family.") }
        guard !zoneDeviceKeys.isEmpty else { throw FamilyReplicaError.notReady("Inglenook hasn't reached the family yet. Try again in a moment.") }
        let request = try FamilyJoinRequest.make(deviceID: deviceID, publicKey: publicKey, signingKey: deviceKey().signingPublicKey, details: details, to: zoneDeviceKeys)
        queue(request.cloudRecord)
    }

    /// The joining person taps that the code matches the other phone. Only then will this phone
    /// open a key from one of those devices. Refused if the keys changed since the code was shown.
    @discardableResult
    public mutating func confirmSafetyCode(_ shown: String) -> Bool {
        guard let code = safetyCode, code == shown else { return false }
        trusted = zoneDeviceKeys
        signers = zoneSigningKeys
        return true
    }

    /// Requests on an approved phone: "Alex's iPhone wants to join".
    public var pendingJoins: [FamilyPendingJoin] {
        guard phase == .member, let key = try? deviceKey() else { return [] }
        let approved = liveDeviceKeys
        return joinRecords.values.compactMap { request in
            guard approved[request.deviceID] == nil, hasTriesLeft(request.deviceID), let details = request.open(with: key, as: deviceID) else { return nil }
            return FamilyPendingJoin(deviceID: request.deviceID, publicKey: request.publicKey, signingKey: request.signingKey, details: details)
        }.sorted { $0.details.deviceName < $1.details.deviceName }
    }

    /// The whole code for a request, from every approved device's key and the new one. Not public:
    /// the screen shows only part of it (`codeToCompare`).
    func safetyCode(for join: FamilyPendingJoin) -> String? {
        try? FamilySafetyCode.display(for: FamilyIdentity.all(liveDeviceKeys, signing: liveSigningKeys)
                                      + [FamilyIdentity.of(publicKey: join.publicKey, signingKey: join.signingKey)])
    }

    /// Approves a joining device, once both people have compared the code. Any approved device may.
    /// `typed` is the last ten digits, read from the new phone. A wrong try is counted here, so keep
    /// this replica when it throws too (`checkTyped`).
    public mutating func approve(_ join: FamilyPendingJoin, as approval: FamilyApproval, typed: String, now: Date = Date()) throws {
        guard phase == .member, let key = currentKey else { throw FamilyReplicaError.notReady("This phone isn't in the family yet.") }
        let decision = FamilyRules.mayApprove(joining: join.deviceID, role: .adult, by: deviceID,
                                              approvedDevices: Set(liveDeviceKeys.keys), removedDevices: removedDevices,
                                              safetyCodeCompared: !TypedCode.digits(typed).isEmpty)
        if case .refused(let reason) = decision { throw FamilyReplicaError.refused(reason) }
        try checkTyped(typed, for: join)
        let device = FamilyDevice(id: join.deviceID, name: Self.clipped(join.details.deviceName, FamilyDevice.maxNameLength), publicKey: join.publicKey,
                                  signingKey: join.signingKey, account: joinCreators[join.deviceID])
        var member: FamilyMember
        switch approval {
        case .newAdult(let colour):
            member = FamilyMember(name: Self.clipped(join.details.memberName, FamilyMember.maxNameLength), colour: colour,
                                  role: .adult, devices: [device])
        case .deviceOf(let id):
            guard let existing = members.first(where: { $0.id == id }), existing.role == .adult else {
                throw FamilyReplicaError.refused(FamilyRules.childrenHaveNoDevice)
            }
            guard existing.devices.count < FamilyMember.maxDevices else {
                throw FamilyReplicaError.refused("They already have \(FamilyMember.maxDevices) devices in the family.")
            }
            member = existing
            member.devices.append(device)
        }
        write(.member(member), now: now)
        queue(Self.cloudRecord(try key.wrap(forDevice: device.id, publicKey: device.publicKey, by: deviceKey(), senderDeviceID: deviceID)))
        if isOrganiser, vouchedEpoch == key.epoch { vouched.insert(device.id) }
        queue(FamilyDeviceKeyRecord(deviceID: device.id, publicKey: device.publicKey, signingKey: device.signingKey).cloudRecord)
        deletions.insert(FamilyJoinRequest.recordName(join.deviceID))
        joinRecords[join.deviceID] = nil
        recomputeTrust()
    }

    /// Turns a request down. The phone can ask again with a new invite.
    public mutating func decline(_ join: FamilyPendingJoin) {
        deletions.insert(FamilyJoinRequest.recordName(join.deviceID))
        joinRecords[join.deviceID] = nil
    }

    // MARK: Sharing

    /// Shares an item, or changes a shared one, after `FamilyShareGate` allows it. Nothing is
    /// sealed or sent until the next sync.
    public mutating func share(_ item: FamilyItem, choices: FamilySharingChoices = .none,
                               marks: any FamilyPrivateMarks = NoPrivateMarks(), learnedFrom: LearningSource? = nil,
                               now: Date = Date()) throws {
        guard phase == .member, let me = memberID else { throw FamilyReplicaError.notReady("This phone isn't in the family yet.") }
        // `addAIKey` is the one way in, since it checks the key isn't somebody's own.
        if case .aiKey = item { throw FamilyReplicaError.refused(FamilyKeyWords.itsOwnScreen) }
        let decision = FamilyShareGate.check(item, me: me, members: members, choices: choices, marks: marks, learnedFrom: learnedFrom)
        if case .refused(let reason) = decision { throw FamilyReplicaError.refused(reason) }
        try item.validate()
        if case .answer(let answer) = item {
            guard let request = requests.first(where: { $0.id == answer.requestID }) else {
                throw FamilyReplicaError.refused("That request isn't here any more.")
            }
            let move = FamilyRules.mayMove(answerState(for: request.id), to: answer.state, by: me, recipient: request.to)
            if case .refused(let reason) = move { throw FamilyReplicaError.refused(reason) }
        }
        try guardNewer(item.recordName)
        write(item, now: now)
    }

    /// Takes a shared item back. Others' phones drop it at their next sync; what they saw stays seen.
    public mutating func unshare(_ item: FamilyItem, now: Date = Date()) throws {
        guard phase == .member else { throw FamilyReplicaError.notReady("This phone isn't in the family yet.") }
        if case .request = item { throw FamilyReplicaError.refused("A request can't be taken back. Ask them to decline it.") }
        if case .aiKey = item { throw FamilyReplicaError.refused(FamilyKeyWords.itsOwnScreen) }
        if case .member(let member) = item, member.role == .adult {
            throw FamilyReplicaError.refused("Remove an adult from Family, so the keys change too.")
        }
        try guardNewer(item.recordName)
        write(item, deleted: true, now: now)
    }

    /// Adds a child: a name and a colour, no device. They show on every adult's phone.
    @discardableResult
    public mutating func addChild(name: String, colour: FamilyColour, now: Date = Date()) throws -> FamilyMember {
        let child = FamilyMember(name: Self.clipped(name, FamilyMember.maxNameLength), colour: colour, role: .child)
        try share(.member(child), now: now)
        return child
    }

    /// Answers a request sent to this phone's adult. Accepting only records the answer: the event
    /// or reminder is added through `ActionValidator` and the user's tap, as any proposal is.
    public mutating func answer(_ requestID: UUID, _ state: FamilyRules.RequestState, now: Date = Date()) throws {
        guard let me = memberID else { throw FamilyReplicaError.notReady("This phone isn't in the family yet.") }
        try share(.answer(FamilyRequestAnswer(requestID: requestID, state: state, by: me)), now: now)
    }

    func guardNewer(_ name: String) throws {
        if newerVersion.contains(name) {
            throw FamilyReplicaError.refused("This was changed on a newer version of Inglenook. Update Inglenook to change it.")
        }
    }

    mutating func write(_ item: FamilyItem, deleted: Bool = false, now: Date) {
        let name = item.recordName
        let existing = entries[name]
        let counter = (existing?.record.counter ?? 0) + 1
        // Later edits carry it on, or a phone still holding that delete would take the item away again.
        let revives = existing.flatMap { $0.record.deleted ? $0.record.counter : $0.record.revivedFrom }
        let record = FamilyRecord(item: item, counter: counter, deviceID: deviceID, deleted: deleted,
                                  author: memberID, at: now, revivedFrom: revives)
        entries[name] = Entry(record: record, serverTag: existing?.serverTag, pending: true, sealedEpoch: existing?.sealedEpoch)
        if case .member = item { recomputeTrust() }
    }

    mutating func queue(_ record: FamilyCloudRecord) {
        outbox[record.name] = record
    }

    static func cloudRecord(_ wrapped: FamilyWrappedKey) -> FamilyCloudRecord {
        FamilyCloudRecord(name: wrappedKeyName(epoch: wrapped.epoch, device: wrapped.deviceID), type: .wrappedKey,
                          payload: FamilyJSON.encode(wrapped))
    }

    static func wrappedKeyName(epoch: UInt32, device: UUID) -> String { "key.\(epoch).\(device.uuidString)" }
    static func epochClaimName(_ epoch: UInt32) -> String { "epoch.\(epoch)" }

    static func clipped(_ text: String, _ max: Int) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(max))
    }

    // MARK: Removing, leaving and changing keys

    /// Takes someone out. A child goes from every phone; nothing else changes. An adult can only be
    /// removed by the organiser, who owns the share: at the next sync their account comes off it, and
    /// only then does the family move to a new key, which their devices never get. Both are kept here
    /// until they are done, so a sync that stops half way is finished by the next. Children stay.
    public mutating func remove(_ memberID: UUID, now: Date = Date()) throws {
        guard phase == .member, let member = members.first(where: { $0.id == memberID }) else {
            throw FamilyReplicaError.notReady("They're not in the family.")
        }
        guard member.id != self.memberID else { throw FamilyReplicaError.refused("To go yourself, choose Leave the family.") }
        if member.role == .child {
            write(.member(member), deleted: true, now: now)
            return
        }
        guard isOrganiser else { throw FamilyReplicaError.refused("Only the person who made the family can remove an adult.") }
        write(.member(member), deleted: true, now: now)
        for device in member.devices { deletions.insert(FamilyDeviceKeyRecord.recordName(device.id)) }
        noteAccounts(of: member.devices)
        leavingShare.formUnion(member.devices.map(\.id))
        planRotation(excluding: Set(member.devices.map(\.id)))
        takeBackAIKey(now: now)
    }

    /// Makes a new family key by hand, wrapped for every approved device, and seals everything again.
    /// It happens at the next sync, after this phone has seen everything already there.
    public mutating func changeKeys() throws {
        guard phase == .member else { throw FamilyReplicaError.notReady("This phone isn't in the family yet.") }
        planRotation(excluding: [])
    }

    /// The keys change at the next sync, after the pull, so nothing already in the zone is left
    /// sealed with the old key.
    mutating func planRotation(excluding gone: Set<UUID>) {
        rotationExcluding = (rotationExcluding ?? []).union(gone)
    }

    /// Before leaving: this device comes off its member, or the member goes if it was their last.
    /// The children and everything else stay.
    mutating func prepareLeave(now: Date) {
        guard let me = memberID, var member = members.first(where: { $0.id == me }) else { return }
        leaving = true
        member.devices.removeAll { $0.id == deviceID }
        write(.member(member), deleted: member.devices.isEmpty, now: now)
        if member.devices.isEmpty { takeBackAIKey(now: now) }
        if let spent = entries[SharedAISpend.recordName(deviceID)]?.record.item { write(spent, deleted: true, now: now) }
        deletions.insert(FamilyDeviceKeyRecord.recordName(deviceID))
    }

    /// Wipes the family from this phone: items, keys and requests. Personal data is not here, so it stays.
    mutating func end(_ notice: String) {
        self = FamilyReplica(deviceID: deviceID, deviceKeyRaw: Data(), isOrganiser: false, phase: .ended(notice))
    }

    mutating func rotate(excluding gone: Set<UUID>) throws {
        guard let current = currentKey else { throw FamilyReplicaError.notReady("This phone has no family key.") }
        // The next free epoch: past any that was claimed, whether or not its key ever came.
        let last = max(current.epoch, highestEpoch)
        let devices = liveDeviceKeys.filter { !gone.contains($0.key) }
        let plan = FamilyRules.keyPlan(after: gone.isEmpty ? .deviceReplacedKey(deviceID) : .removed(gone.sorted { $0.uuidString < $1.uuidString }),
                                       epoch: last, devices: Set(liveDeviceKeys.keys))
        if case .end = plan { throw FamilyReplicaError.refused("No device would be left in the family.") }
        guard !devices.isEmpty, last < .max else { throw FamilyReplicaError.refused("No device would be left in the family.") }
        let next = FamilyKey(epoch: last + 1)
        let mine = try deviceKey()
        let wrapped = try devices.sorted { $0.key.uuidString < $1.key.uuidString }.map {
            try next.wrap(forDevice: $0.key, publicKey: $0.value, by: mine, senderDeviceID: deviceID)
        }
        keys[next.epoch] = next.rawRepresentation
        highestEpoch = next.epoch
        // What an earlier change left unsent is replaced: its key may be wrapped for a device that has gone.
        outbox = outbox.filter { $0.value.type != .wrappedKey }
        // Claim the epoch first: if another phone changed the keys at the same moment, its claim
        // wins and this phone takes its key instead (`lostRotation`). The random id is how this phone
        // knows its own claim when it went through and the answer was lost.
        queue(FamilyCloudRecord(name: Self.epochClaimName(next.epoch), type: .wrappedKey, payload: FamilyJSON.encode(["claim": UUID()])))
        for wrap in wrapped { queue(Self.cloudRecord(wrap)) }
        vouchedEpoch = next.epoch
        vouched = Set(devices.keys)
        // Every item is now sealed with an older key than this one, so each goes again (`mustSend`).
        for (name, record) in held where newerVersion.contains(name) {
            guard let epoch = try? FamilyKey.epoch(of: record.payload), let old = key(for: epoch),
                  let box = try? next.reseal(record.payload, from: old, recordName: name, recordType: Self.itemType) else { continue }
            var resealed = record
            resealed.payload = box
            queue(resealed)
        }
        rotationExcluding = nil
        claimedExcluding = gone
    }

    /// The devices to leave out of a new key now, or nil when the keys needn't change yet. Leaving
    /// someone out never waits. A change by hand does while someone else's new key is on its way, for
    /// `claimPatience` syncs: after that their phone isn't going to send it, so this one moves past it.
    var rotationDue: Set<UUID>? {
        guard phase == .member, let excluding = rotationExcluding else { return nil }
        if excluding.isEmpty, claimAhead, claimWaits < Self.claimPatience { return nil }
        return excluding
    }

    /// An epoch is claimed that this phone has no key for.
    var claimAhead: Bool { highestEpoch > (epoch ?? 0) }

    /// Whether someone is waiting to be left out of the keys. Nothing is sealed until they are, since
    /// their devices hold the key this phone would seal it with.
    var mustLeaveSomeoneOut: Bool { rotationExcluding?.isEmpty == false }

    /// Until a new key that leaves someone out has been sent, for the Family screen.
    public var keysNotice: String? {
        let sending = !claimedExcluding.isEmpty && outbox.values.contains { $0.type == .wrappedKey }
        return phase == .member && (mustLeaveSomeoneOut || sending) ? FamilyRules.keysWaitingNotice : nil
    }

    /// The organiser's phone wraps the current key for each approved device it hasn't yet: one someone
    /// else approved, or, when someone else changed the keys, all of them. That phone may not have known
    /// of every device, and a device takes a key only from one it trusts already, which the organiser's
    /// always is. So nobody who stays is left without the key.
    mutating func vouch() {
        guard isOrganiser, phase == .member, !mustLeaveSomeoneOut, !claimAhead || claimWaits >= Self.claimPatience,
              let key = currentKey, let mine = try? deviceKey() else { return }
        if vouchedEpoch != key.epoch {
            vouchedEpoch = key.epoch
            vouched = []
        }
        for (id, publicKey) in liveDeviceKeys where id != deviceID && !vouched.contains(id) {
            guard let wrap = try? key.wrap(forDevice: id, publicKey: publicKey, by: mine, senderDeviceID: deviceID) else { continue }
            var record = Self.cloudRecord(wrap)
            // Beside the one its approver or the key's maker wrote, not over it.
            record.name += ".\(deviceID.uuidString)"
            queue(record)
            vouched.insert(id)
        }
    }

    // MARK: Who is on the share

    /// Keeps the account of each of these devices while their records still say it.
    mutating func noteAccounts(of devices: [FamilyDevice]) {
        guard isOrganiser else { return }
        for device in devices where joinCreators[device.id] == nil { joinCreators[device.id] = device.account }
    }

    /// Approved devices other than this one, each with the account it came in with, if known.
    private var stayingDevices: [FamilyDeviceAccount] {
        liveDeviceKeys.keys.filter { $0 != deviceID }.map { FamilyDeviceAccount(id: $0, account: accounts[$0]) }
    }

    private var leavingDevices: [FamilyDeviceAccount] {
        leavingShare.map { FamilyDeviceAccount(id: $0, account: accounts[$0]) }
    }

    /// Accounts with a join request nobody has answered.
    private var askingAccounts: Set<String> {
        let approved = liveDeviceKeys
        return Set(joinRecords.keys.filter { approved[$0] == nil }.compactMap { joinCreators[$0] })
    }

    /// Whether the organiser's phone has to read the share: someone is to come off it, or an approved
    /// device's account hasn't been checked against it.
    var mustReadShare: Bool {
        guard isOrganiser, phase == .member else { return false }
        return !leavingShare.isEmpty || stayingDevices.contains { $0.account == nil }
    }

    /// Takes in the share's list, and returns the accounts to take off it.
    mutating func readShare(_ participants: [FamilyParticipant]) -> Set<String> {
        let devices = (stayingDevices + leavingDevices).map { FamilyDeviceAccount(id: $0.id, account: joinCreators[$0.id]) }
        accounts = FamilyShareRules.match(devices, known: accounts, participants: participants, asking: askingAccounts)
        return FamilyShareRules.toTakeOff(participants, staying: stayingDevices, leaving: leavingDevices, asking: askingAccounts)
    }

    mutating func tookOffShare(_ off: Set<String>, from participants: [FamilyParticipant]) {
        for id in FamilyShareRules.settled(participants, staying: stayingDevices, leaving: leavingDevices, takenOff: off, asking: askingAccounts) {
            leavingShare.remove(id)
            accounts[id] = nil
            joinCreators[id] = nil
        }
    }

    // MARK: When the family's space can't be reached

    /// iCloud says the family's space isn't there. Nothing is wiped: what was shared is kept for
    /// `FamilyRules.daysKeptWithoutSpace`, and each sync looks again.
    mutating func spaceWent(at date: Date) {
        spaceGoneSince = spaceGoneSince ?? date
        dropOthersAIKey()
    }

    func spaceLongGone(at date: Date) -> Bool {
        guard let spaceGoneSince else { return false }
        return date.timeIntervalSince(spaceGoneSince) >= Double(FamilyRules.daysKeptWithoutSpace) * 86_400
    }

    /// The space is back, with everything in it. Only if it lists this phone: one that doesn't is
    /// another family's, or no longer has this phone in it. Returns false then, and nothing changes.
    mutating func spaceCameBack(_ changes: FamilyChanges) -> Bool {
        let names = Set(changes.records.map(\.name))
        let own = FamilyDeviceKeyRecord.recordName(deviceID)
        if phase == .member { guard names.contains(own) || outbox[own] != nil else { return false } }
        spaceGoneSince = nil
        zoneDeviceKeys = [:]
        zoneSigningKeys = [:]
        joinRecords = [:]
        for name in entries.keys where !names.contains(name) { forgetServerCopy(name) }
        return true
    }

    /// iCloud no longer has this item, and nobody took it back, so this phone sends its copy again.
    mutating func forgetServerCopy(_ name: String) {
        entries[name]?.serverTag = nil
        entries[name]?.sealedEpoch = nil
    }

    mutating func verificationNeeded(_ needed: Bool) { needsVerification = needed }

    /// Another phone claimed the same epoch first. Drop this phone's key for it; the next pull
    /// brings theirs. If this phone was leaving devices out, it changes the keys again after.
    mutating func lostRotation(_ claim: String) {
        guard let epoch = UInt32(claim.dropFirst("epoch.".count)) else { return }
        keys[epoch] = nil
        highestEpoch = max(highestEpoch, epoch)
        vouchedEpoch = nil
        // Resealed items went with the lost key: they are sealed again once the winner's key comes.
        outbox = outbox.filter { !$0.key.hasPrefix("key.\(epoch).") && $0.key != claim && $0.value.type != .item }
        if !claimedExcluding.isEmpty { rotationExcluding = claimedExcluding }
        claimedExcluding = []
        openKeys()
    }

    // MARK: Taking in what came

    /// Takes in a fetch. Keys first, then items, so a new phone opens everything in one go, and one
    /// that missed a key change reads the items with the new key and not with the old.
    mutating func ingest(_ changes: FamilyChanges) {
        // The organiser takes a removed device's public key off the zone. The list that says so is
        // sealed with a key this device is no longer given, so this is how it knows, if it can still look.
        if phase == .member, seenSelf, !leaving, changes.deletions.contains(FamilyDeviceKeyRecord.recordName(deviceID)) {
            end(FamilyRules.removedNotice)
            return
        }
        let before = seenSelf ? Set(trusted.keys) : []
        let adultsBefore = seenSelf ? Set(adults.map(\.id)) : [], keyBefore = aiKeyID
        for name in changes.deletions {
            if name.hasPrefix("device."), let id = UUID(uuidString: String(name.dropFirst("device.".count))) {
                zoneDeviceKeys[id] = nil
                zoneSigningKeys[id] = nil
            }
            if name.hasPrefix("join."), let id = UUID(uuidString: String(name.dropFirst("join.".count))) { joinRecords[id] = nil }
            held[name] = nil
            heldKeys[name] = nil
            forgetServerCopy(name)
        }
        for record in changes.records {
            switch record.type {
            case .deviceKey:
                if let value = try? FamilyJSON.decoder.decode(FamilyDeviceKeyRecord.self, from: record.payload),
                   value.publicKey.count == FamilyDevice.publicKeyLength {
                    zoneDeviceKeys[value.deviceID] = value.publicKey
                    zoneSigningKeys[value.deviceID] = value.signingKey
                }
            case .joinRequest:
                if let value = try? FamilyJSON.decoder.decode(FamilyJoinRequest.self, from: record.payload) {
                    joinRecords[value.deviceID] = value
                    // Once a device is approved, the account it came in with stands.
                    if record.name == FamilyJoinRequest.recordName(value.deviceID), liveDeviceKeys[value.deviceID] == nil {
                        joinCreators[value.deviceID] = record.creator
                    }
                }
            case .wrappedKey:
                if record.name.hasPrefix("key.") { heldKeys[record.name] = record }
                if record.name.hasPrefix("epoch."), let claimed = UInt32(record.name.dropFirst("epoch.".count)),
                   claimed <= max(epoch ?? 0, highestEpoch) &+ Self.maxClaimLead {
                    highestEpoch = max(highestEpoch, claimed)
                }
            case .item, .chatBell, .deviceItem, .deviceWrappedKey, .devicePublicKey, .deviceJoin:
                // Items come after the keys. A bell says nothing by itself. Own-device types never belong in the family's zone.
                continue
            }
        }
        openKeys()
        // The members first: they say whose signature is whose.
        let items = changes.records.filter { $0.type == .item }, isMember = { (record: FamilyCloudRecord) in record.name.hasPrefix("member.") }
        for record in items where isMember(record) { ingestItem(record) }
        recomputeTrust()
        guard phase != .ended(FamilyRules.removedNotice) else { return }
        for record in items where !isMember(record) { ingestItem(record) }
        retryHeld()
        recomputeTrust()
        // A key from a device the members have only now listed.
        openKeys()
        guard phase != .ended(FamilyRules.removedNotice) else { return }
        if isOrganiser, phase == .member {
            noteAccounts(of: adults.flatMap(\.devices))
            buryRemoved()
            let gone = before.subtracting(trusted.keys)
            if !gone.isEmpty {
                leavingShare.formUnion(gone)
                planRotation(excluding: gone)
            }
            // An adult has gone, and the key here is one they had. A newer one, added since, stays.
            if let keyBefore, !adultsBefore.isSubset(of: adults.map(\.id)), aiKeyID == keyBefore {
                takeBackAIKey(now: Date())
            }
            vouch()
        }
        changeToken = changes.token
    }

    /// A change to a removed adult's record that crossed with the removal, or was written so as to
    /// outlast it, is taken out again, so they don't come back to anyone's list.
    private mutating func buryRemoved() {
        for member in adults where !member.devices.isEmpty && member.devices.allSatisfy({ removedDevices.contains($0.id) }) {
            write(.member(member), deleted: true, now: Date())
        }
    }

    /// Opens wrapped keys meant for this device from a device it trusts, and then what they open.
    mutating func openKeys() {
        var progress = true
        while progress {
            progress = false
            for (name, record) in heldKeys {
                guard let wrapped = try? FamilyJSON.decoder.decode(FamilyWrappedKey.self, from: record.payload),
                      wrapped.deviceID == deviceID else {
                    heldKeys[name] = nil
                    continue
                }
                // This phone's own wrap is only for getting back a key it made and didn't keep, when it
                // was closed part way through sending it.
                let own = wrapped.senderDeviceID == deviceID
                guard keys[wrapped.epoch] == nil else {
                    // Someone else's is kept while this phone holds its own key for that epoch: if its
                    // claim loses, this is the one to use.
                    if own { heldKeys[name] = nil }
                    continue
                }
                guard let senderKey = own ? publicKey : trusted[wrapped.senderDeviceID], let mine = try? deviceKey(),
                      let key = try? wrapped.unwrap(with: mine, deviceID: deviceID, sender: wrapped.senderDeviceID, senderPublicKey: senderKey)
                else { continue }
                keys[key.epoch] = key.rawRepresentation
                highestEpoch = max(highestEpoch, key.epoch)
                heldKeys[name] = nil
                if phase == .joining { phase = .member }
                progress = true
            }
            if progress {
                for record in held.values.sorted(by: { $0.name < $1.name }) { ingestItem(record) }
                recomputeTrust()
            }
        }
    }

    /// Looks again at what is held for want of its signer, now that the members are in.
    mutating func retryHeld() {
        let current = epoch
        recomputeTrust()
        for record in held.values.sorted(by: { $0.name < $1.name })
        where !newerVersion.contains(record.name) && (try? FamilyKey.epoch(of: record.payload)) == current { ingestItem(record) }
    }

    /// Opens one item and settles it against this phone's copy. Only items sealed with the current key
    /// are taken in. One sealed with a key since replaced was written before the change, or by a device
    /// that has been left out, so it is held until whoever wrote it seals it again, as each phone does
    /// for its own copies once it has the new key (`mustSend`).
    mutating func ingestItem(_ record: FamilyCloudRecord) {
        let name = record.name
        guard let boxEpoch = try? FamilyKey.epoch(of: record.payload) else {
            // A box this version can't read the start of: a newer one. Kept, never deleted.
            held[name] = record
            newerVersion.insert(name)
            return
        }
        guard let current = epoch, boxEpoch == current, let key = key(for: boxEpoch),
              let plain = try? key.open(record.payload, recordName: name, recordType: Self.itemType) else {
            held[name] = record
            // This phone's own copy goes over an outdated one.
            if let current = epoch, boxEpoch < current {
                entries[name]?.serverTag = record.tag
                entries[name]?.sealedEpoch = boxEpoch
            }
            return
        }
        let incoming: FamilyRecord, signed: FamilySignedRecord
        do {
            signed = try FamilySignedRecord(reading: plain)
            // Looked at before it is read, so a forged one can't pass as a newer version's.
            if let signer = signingKey(of: signed.signer), !signed.isSigned(named: name, with: signer) { throw FamilySignedRecord.Problem.unsigned }
            incoming = try FamilyRecord.decode(signed.record)
        } catch FamilySignedRecord.Problem.unsigned {
            refuseForged(record)
            return
        } catch FamilySignedRecord.Problem.newer {
            held[name] = record
            newerVersion.insert(name)
            return
        } catch FamilyModelError.unsupportedVersion, FamilyModelError.unknownKind {
            held[name] = record
            newerVersion.insert(name)
            return
        } catch {
            held[name] = record
            return
        }
        guard incoming.name == name else { return }
        switch check(signed, incoming) {
        case .good: break
        case .wait:
            held[name] = record
            return
        case .forged:
            refuseForged(record, incoming: incoming)
            return
        }
        if settingFromAChild(incoming) {
            keepSetting(over: incoming, record: record)
            return
        }
        let wasHeld = held[name] != nil
        held[name] = nil
        newerVersion.remove(name)
        if saysItIsOurs(incoming, wasHeld: wasHeld) {
            keepOurs(over: incoming, record: record)
            return
        }
        // The chat is switched off here, or never was for this phone: nothing of it is kept but what waits to be taken back.
        if name.hasPrefix(SharedChat.prefix) {
            guard takesChats || entries[name] != nil else { return }
            if takesChats { noteNew(incoming, isFirst: entries[name] == nil) }
        }
        defer { dropChatIfOff(name) }
        if var local = entries[name], FamilyMerge.resolve(local: local.record.stamp, server: incoming.stamp) == .local {
            // An older copy never replaces a newer one: this phone's goes again.
            local.serverTag = record.tag
            local.sealedEpoch = boxEpoch
            local.pending = true
            entries[name] = local
        } else {
            entries[name] = Entry(record: incoming, serverTag: record.tag, pending: false, sealedEpoch: boxEpoch,
                                  signature: FamilySignatureKept(signed, of: incoming))
        }
    }

    /// Whether a chat's words or the family's AI key say they were written on this phone and weren't. Both are kept here before
    /// they are sent, so only when everything is read from the start can one come that isn't here already.
    /// - Parameter wasHeld: it had come before, and couldn't be opened then.
    private func saysItIsOurs(_ incoming: FamilyRecord, wasHeld: Bool) -> Bool {
        guard incoming.deviceID == deviceID, incoming.counter < FamilyRecord.maxCounter else { return false }
        switch incoming.item {
        case .chat?, .aiKey(.key(_))?: break
        default: return false
        }
        guard let local = entries[incoming.name]?.record else { return changeToken != nil && !wasHeld }
        guard incoming.counter >= local.counter, let ours = try? local.encoded(), let theirs = try? incoming.encoded() else { return false }
        return ours != theirs
    }

    /// This phone's copy goes again over one it didn't write. With none here, nothing is taken in.
    private mutating func keepOurs(over incoming: FamilyRecord, record: FamilyCloudRecord) {
        guard var local = entries[incoming.name] else { return }
        local.record.counter = max(local.record.counter, incoming.counter) + 1
        local.serverTag = record.tag
        local.sealedEpoch = nil
        local.pending = true
        entries[incoming.name] = local
    }

    /// The approved devices, from the members, once this phone has found itself among them. A device
    /// that goes is never trusted again, whatever a later record says: it can only come back as a new
    /// device, with a new key and a new code.
    mutating func recomputeTrust() {
        let live = liveDeviceKeys
        guard live[deviceID] != nil else {
            if seenSelf, phase == .member, !leaving { end(FamilyRules.removedNotice) }
            return
        }
        memberID = members.first { $0.devices.contains { $0.id == deviceID } }?.id
        // The first time, `trusted` came from the safety code and not from the members: one that isn't
        // listed yet may only be still to come.
        if seenSelf { removedDevices.formUnion(Set(trusted.keys).subtracting(live.keys)) }
        seenSelf = true
        trusted = live
        learnSigners()
    }

    // MARK: Pushing

    /// Plain records to write: epoch claims first, then wrapped keys, device keys and join requests.
    var outboxInOrder: [FamilyCloudRecord] {
        func rank(_ record: FamilyCloudRecord) -> Int {
            if record.name.hasPrefix("epoch.") { return 0 }
            switch record.type {
            case .wrappedKey: return 1
            case .deviceKey: return 2
            case .joinRequest: return 3
            case .item: return 4
            case .chatBell, .deviceItem, .deviceWrappedKey, .devicePublicKey, .deviceJoin: return 5
            }
        }
        return outbox.values.sorted { (rank($0), $0.name) < (rank($1), $1.name) }
    }

    mutating func outboxSaved(_ saved: FamilyCloudRecord) {
        outbox[saved.name] = nil
        if saved.type == .item { held[saved.name] = saved }
        if !outbox.values.contains(where: { $0.type == .wrappedKey }) { claimedExcluding = [] }
    }

    /// A plain record that already exists: the server's stands.
    mutating func outboxDropped(_ name: String) {
        outbox[name] = nil
    }

    /// Whether this item has to go: it changed here, or iCloud's copy is sealed with an older key.
    /// Never over a copy from a newer version, which this one can't read.
    func mustSend(_ name: String, _ entry: Entry) -> Bool {
        guard !newerVersion.contains(name) else { return false }
        return entry.pending || (entry.sealedEpoch ?? 0) < (epoch ?? 0)
    }

    /// Items to send, sealed with the current key, each with the stamp it was sealed at.
    func outgoingItems() throws -> [(record: FamilyCloudRecord, stamp: FamilyMerge.Stamp)] {
        guard let key = currentKey else { return [] }
        return try entries.filter { mustSend($0.key, $0.value) }.sorted { $0.key < $1.key }.map { name, entry in
            let box = try key.seal(signed(entry), recordName: name, recordType: Self.itemType)
            return (FamilyCloudRecord(name: name, type: .item, payload: box, tag: entry.serverTag), entry.record.stamp)
        }
    }

    mutating func itemSaved(_ saved: FamilyCloudRecord, stamp: FamilyMerge.Stamp) {
        guard var entry = entries[saved.name] else { return }
        held[saved.name] = nil
        entry.serverTag = saved.tag
        entry.sealedEpoch = try? FamilyKey.epoch(of: saved.payload)
        // Still waiting if it changed again while the save was out.
        if entry.record.stamp == stamp { entry.pending = false }
        entries[saved.name] = entry
        dropChatIfOff(saved.name)
    }

    mutating func deleted(_ name: String) { deletions.remove(name) }
    mutating func synced(at date: Date) {
        lastSynced = date
        claimWaits = claimAhead ? claimWaits + 1 : 0
    }

    // MARK: Keys

    var currentKey: FamilyKey? {
        guard let epoch = keys.keys.max() else { return nil }
        return key(for: epoch)
    }

    func key(for epoch: UInt32) -> FamilyKey? {
        keys[epoch].flatMap { try? FamilyKey(epoch: epoch, rawRepresentation: $0) }
    }

    /// The epoch of the key this phone seals with now.
    public var epoch: UInt32? { keys.keys.max() }

    /// Approved devices and their keys, from the live members. Never one that has been removed.
    var liveDeviceKeys: [UUID: Data] {
        var result: [UUID: Data] = [:]
        for member in members where member.role == .adult {
            for device in member.devices where !removedDevices.contains(device.id) { result[device.id] = device.publicKey }
        }
        return result
    }

    var liveSigningKeys: [UUID: Data] {
        var result: [UUID: Data] = [:]
        for id in liveDeviceKeys.keys { result[id] = signingKey(of: id) }
        return result
    }

    // MARK: What the screens show

    func live<T>(_ pick: (FamilyItem) -> T?) -> [(T, FamilyRecord)] {
        entries.values.filter { !$0.record.deleted }.compactMap { entry in entry.record.item.flatMap(pick).map { ($0, entry.record) } }
    }

    /// Everyone in the family, adults first, then by name.
    public var members: [FamilyMember] {
        live(\.asMember).map(\.0)
            .sorted { ($0.role == .adult ? 0 : 1, $0.name, $0.id.uuidString) < ($1.role == .adult ? 0 : 1, $1.name, $1.id.uuidString) }
    }

    public var adults: [FamilyMember] { members.filter { $0.role == .adult } }
    public var children: [FamilyMember] { members.filter { $0.role == .child } }
    public var me: FamilyMember? { memberID.flatMap { id in members.first { $0.id == id } } }

    public var personTags: [SharedPersonTag] {
        live(\.asPersonTag).map(\.0).sorted { $0.title < $1.title }
    }

    public var chores: [ChoreAssignment] {
        live(\.asChore).map(\.0).sorted { $0.reminderExternalID < $1.reminderExternalID }
    }

    public var facts: [SharedFact] {
        live(\.asFact).map(\.0).sorted { $0.text < $1.text }
    }

    public var stars: [SharedStarAward] {
        live(\.asStar).map(\.0).sorted { ($0.day, $0.choreExternalID) < ($1.day, $1.choreExternalID) }
    }

    public var collections: [SharedCollection] {
        live(\.asCollection).map(\.0).sorted { $0.name < $1.name }
    }

    public var eventOwners: [SharedEventOwner] {
        live(\.asEventOwner).map(\.0)
            .sorted { ($0.eventExternalID, $0.day ?? "") < ($1.eventExternalID, $1.day ?? "") }
    }

    public var requests: [FamilyRequest] {
        live(\.asRequest).map(\.0).sorted { $0.createdAt < $1.createdAt }
    }

    /// A request's state. Only an answer from the person it went to counts.
    public func answerState(for requestID: UUID) -> FamilyRules.RequestState {
        guard let request = requests.first(where: { $0.id == requestID }) else { return .pending }
        let answers = live(\.asAnswer)
        guard let found = answers.first(where: { $0.0.requestID == requestID && $0.0.by == request.to && $0.1.author == request.to }) else {
            return .pending
        }
        return found.0.state
    }

    /// Requests for this phone's adult that wait for their tap, checked against this phone's own
    /// grants. Whatever the grants say, each waits (rule 4).
    public func waitingRequests(policy: AccessPolicy) -> [FamilyIncomingRequest] {
        guard let me = memberID else { return [] }
        let names = Dictionary(members.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return requests.filter { $0.to == me && answerState(for: $0.id) == .pending }.map { request in
            let action = request.proposedAction
            return FamilyIncomingRequest(request: request, action: action, decision: FamilyRules.decide(request: action, policy: policy),
                                         fromName: names[request.from] ?? "Someone who has left",
                                         forName: request.forMember.flatMap { names[$0] })
        }
    }

    /// Who shared an item and when, for the line under it.
    public func provenance(of item: FamilyItem) -> FamilyProvenance? {
        guard let record = entries[item.recordName]?.record, let author = record.author else { return nil }
        let name = author == memberID ? "You" : (members.first { $0.id == author }?.name ?? "Someone who has left")
        return FamilyProvenance(name: name, at: record.at)
    }

    /// Items waiting to be sent.
    public var waitingToSend: Int { entries.filter { mustSend($0.key, $0.value) }.count }

    /// Said once anything here came from a newer version: never deleted, and never shown as empty.
    public var updateNote: String? {
        newerVersion.isEmpty ? nil : FamilySync.updateNote
    }
}

extension FamilyItem {
    var asMember: FamilyMember? { if case .member(let value) = self { return value }; return nil }
    var asPersonTag: SharedPersonTag? { if case .personTag(let value) = self { return value }; return nil }
    var asChore: ChoreAssignment? { if case .chore(let value) = self { return value }; return nil }
    var asFact: SharedFact? { if case .fact(let value) = self { return value }; return nil }
    var asRequest: FamilyRequest? { if case .request(let value) = self { return value }; return nil }
    var asAnswer: FamilyRequestAnswer? { if case .answer(let value) = self { return value }; return nil }
    var asStar: SharedStarAward? { if case .star(let value) = self { return value }; return nil }
    var asCollection: SharedCollection? { if case .collection(let value) = self { return value }; return nil }
    var asEventOwner: SharedEventOwner? { if case .eventOwner(let value) = self { return value }; return nil }
}
