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

        init(record: FamilyRecord, serverTag: String?, pending: Bool) {
            self.record = record
            self.serverTag = serverTag
            self.pending = pending
        }

        enum CodingKeys: String, CodingKey { case record, serverTag, pending }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            record = try FamilyRecord.decode(c.decode(Data.self, forKey: .record))
            serverTag = try c.decodeIfPresent(String.self, forKey: .serverTag)
            pending = try c.decode(Bool.self, forKey: .pending)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(record.encoded(), forKey: .record)
            try c.encodeIfPresent(serverTag, forKey: .serverTag)
            try c.encode(pending, forKey: .pending)
        }
    }

    static let itemType = FamilyCloudRecord.RecordType.item.rawValue

    public let deviceID: UUID
    var deviceKeyRaw: Data
    public private(set) var memberID: UUID?
    /// The phone that made the family. Only it can take an adult off the share or stop the family.
    public private(set) var isOrganiser: Bool
    public private(set) var phase: Phase
    /// A joining phone's own names, sealed into its request.
    var joinDetails: FamilyJoinDetails?
    var keys: [UInt32: Data] = [:]
    /// Approved devices' public keys: from the safety code while joining, then from the members.
    var trusted: [UUID: Data] = [:]
    var removedDevices: Set<UUID> = []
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
    var joinRecords: [UUID: FamilyJoinRequest] = [:]
    var heldKeys: [String: FamilyCloudRecord] = [:]
    /// Plain records to write: epoch claims, wrapped keys, device keys and a join request.
    var outbox: [String: FamilyCloudRecord] = [:]
    var deletions: Set<String> = []
    var participantsToRemove: [String] = []
    /// Devices to leave out of the next key, when the organiser saw someone leave.
    var rotationExcluding: Set<UUID>?
    var changeToken: Data?
    /// Meals and recipes changed here that couldn't be shared, by record name: the family's older copy must not replace them.
    var keptHere: Set<String>?
    public private(set) var lastSynced: Date?
    /// Wrong tries at typing a new phone's code (`TypedCode`).
    var codeTries: CodeTries?

    // MARK: Starting and joining

    /// The organiser's phone, making the family. Its first key is epoch 1.
    public static func start(memberName: String, colour: FamilyColour, deviceName: String,
                             accountReference: String? = nil, now: Date = Date()) throws -> FamilyReplica {
        let deviceKey = FamilyDeviceKey()
        var replica = FamilyReplica(deviceID: UUID(), deviceKeyRaw: deviceKey.rawRepresentation, isOrganiser: true, phase: .member)
        let key = FamilyKey(epoch: 1)
        replica.keys[1] = key.rawRepresentation
        let device = FamilyDevice(id: replica.deviceID, name: Self.clipped(deviceName, FamilyDevice.maxNameLength), publicKey: deviceKey.publicKey)
        let member = FamilyMember(name: Self.clipped(memberName, FamilyMember.maxNameLength), colour: colour, role: .adult,
                                  devices: [device], accountReference: accountReference)
        replica.memberID = member.id
        replica.write(.member(member), now: now)
        let wrapped = try key.wrap(forDevice: replica.deviceID, publicKey: deviceKey.publicKey, by: deviceKey, senderDeviceID: replica.deviceID)
        replica.queue(Self.cloudRecord(wrapped))
        replica.queue(FamilyDeviceKeyRecord(deviceID: replica.deviceID, publicKey: deviceKey.publicKey).cloudRecord)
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

    func deviceKey() throws -> FamilyDeviceKey { try FamilyDeviceKey(rawRepresentation: deviceKeyRaw) }

    public var publicKey: Data { (try? deviceKey().publicKey) ?? Data() }

    /// The code a joining phone shows, once it has read the family's device keys.
    public var safetyCode: String? {
        guard phase == .joining, !zoneDeviceKeys.isEmpty else { return nil }
        return try? FamilySafetyCode.display(for: Array(zoneDeviceKeys.values) + [publicKey])
    }

    /// Asks to join: the names sealed to each device the family lists. Needs one sync first.
    public mutating func requestToJoin() throws {
        guard phase == .joining, let details = joinDetails else { throw FamilyReplicaError.notReady("This phone isn't joining a family.") }
        guard !zoneDeviceKeys.isEmpty else { throw FamilyReplicaError.notReady("Inglenook hasn't reached the family yet. Try again in a moment.") }
        let request = try FamilyJoinRequest.make(deviceID: deviceID, publicKey: publicKey, details: details, to: zoneDeviceKeys)
        queue(request.cloudRecord)
    }

    /// The joining person taps that the code matches the other phone. Only then will this phone
    /// open a key from one of those devices. Refused if the keys changed since the code was shown.
    @discardableResult
    public mutating func confirmSafetyCode(_ shown: String) -> Bool {
        guard let code = safetyCode, code == shown else { return false }
        trusted = zoneDeviceKeys
        return true
    }

    /// Requests on an approved phone: "Alex's iPhone wants to join".
    public var pendingJoins: [FamilyPendingJoin] {
        guard phase == .member, let key = try? deviceKey() else { return [] }
        let approved = liveDeviceKeys
        return joinRecords.values.compactMap { request in
            guard approved[request.deviceID] == nil, hasTriesLeft(request.deviceID), let details = request.open(with: key, as: deviceID) else { return nil }
            return FamilyPendingJoin(deviceID: request.deviceID, publicKey: request.publicKey, details: details)
        }.sorted { $0.details.deviceName < $1.details.deviceName }
    }

    /// The whole code for a request, from every approved device's key and the new one. Not public:
    /// the screen shows only part of it (`codeToCompare`).
    func safetyCode(for join: FamilyPendingJoin) -> String? {
        try? FamilySafetyCode.display(for: Array(liveDeviceKeys.values) + [join.publicKey])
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
        let device = FamilyDevice(id: join.deviceID, name: Self.clipped(join.details.deviceName, FamilyDevice.maxNameLength), publicKey: join.publicKey)
        var member: FamilyMember
        switch approval {
        case .newAdult(let colour):
            member = FamilyMember(name: Self.clipped(join.details.memberName, FamilyMember.maxNameLength), colour: colour,
                                  role: .adult, devices: [device], accountReference: join.details.accountReference)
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
        queue(FamilyDeviceKeyRecord(deviceID: device.id, publicKey: device.publicKey).cloudRecord)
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
        let revives = existing.flatMap { $0.record.deleted && !deleted ? $0.record.counter : nil }
        let record = FamilyRecord(item: item, counter: counter, deviceID: deviceID, deleted: deleted,
                                  author: memberID, at: now, revivedFrom: revives)
        entries[name] = Entry(record: record, serverTag: existing?.serverTag, pending: true)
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
    /// removed by the organiser, who owns the share: their account comes off it, and the family
    /// moves to a new key their devices never get. Children stay.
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
        if let reference = member.accountReference { participantsToRemove.append(reference) }
        planRotation(excluding: Set(member.devices.map(\.id)))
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
        deletions.insert(FamilyDeviceKeyRecord.recordName(deviceID))
    }

    /// Wipes the family from this phone: items, keys and requests. Personal data is not here, so it stays.
    mutating func end(_ notice: String) {
        self = FamilyReplica(deviceID: deviceID, deviceKeyRaw: Data(), isOrganiser: false, phase: .ended(notice))
    }

    mutating func rotate(excluding gone: Set<UUID>) throws {
        guard let current = currentKey else { throw FamilyReplicaError.notReady("This phone has no family key.") }
        let devices = liveDeviceKeys.filter { !gone.contains($0.key) }
        let plan = FamilyRules.keyPlan(after: gone.isEmpty ? .deviceReplacedKey(deviceID) : .removed(gone.sorted { $0.uuidString < $1.uuidString }),
                                       epoch: current.epoch, devices: Set(liveDeviceKeys.keys))
        if case .end = plan { throw FamilyReplicaError.refused("No device would be left in the family.") }
        let (next, wrapped) = try current.rotated(for: devices, by: deviceKey(), senderDeviceID: deviceID)
        keys[next.epoch] = next.rawRepresentation
        // Claim the epoch first: if another phone changed the keys at the same moment, its claim
        // wins and this phone takes its key instead (`lostRotation`).
        queue(FamilyCloudRecord(name: Self.epochClaimName(next.epoch), type: .wrappedKey, payload: Data("{}".utf8)))
        for wrap in wrapped { queue(Self.cloudRecord(wrap)) }
        for name in entries.keys { entries[name]?.pending = true }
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

    /// Another phone claimed the same epoch first. Drop this phone's key for it; the next pull
    /// brings theirs. If this phone was leaving devices out, it changes the keys again after.
    mutating func lostRotation(_ claim: String) {
        guard let epoch = UInt32(claim.dropFirst("epoch.".count)) else { return }
        keys[epoch] = nil
        // Resealed items went with the lost key: they are sealed again once the winner's key comes.
        outbox = outbox.filter { !$0.key.hasPrefix("key.\(epoch).") && $0.key != claim && $0.value.type != .item }
        if !claimedExcluding.isEmpty { rotationExcluding = claimedExcluding }
        claimedExcluding = []
        openKeys()
    }

    // MARK: Taking in what came

    /// Takes in a fetch. Keys first, then items, so a new phone opens everything in one go.
    mutating func ingest(_ changes: FamilyChanges) {
        for name in changes.deletions {
            if name.hasPrefix("device."), let id = UUID(uuidString: String(name.dropFirst("device.".count))) { zoneDeviceKeys[id] = nil }
            if name.hasPrefix("join."), let id = UUID(uuidString: String(name.dropFirst("join.".count))) { joinRecords[id] = nil }
            held[name] = nil
        }
        let order: [FamilyCloudRecord.RecordType] = [.deviceKey, .joinRequest, .wrappedKey, .item]
        // Own-device types never belong in the family's zone: ignored if found there.
        let familyRecords = changes.records.filter { order.contains($0.type) }
        for record in familyRecords.sorted(by: { order.firstIndex(of: $0.type)! < order.firstIndex(of: $1.type)! }) {
            switch record.type {
            case .deviceKey:
                if let value = try? FamilyJSON.decoder.decode(FamilyDeviceKeyRecord.self, from: record.payload),
                   value.publicKey.count == FamilyDevice.publicKeyLength {
                    zoneDeviceKeys[value.deviceID] = value.publicKey
                }
            case .joinRequest:
                if let value = try? FamilyJSON.decoder.decode(FamilyJoinRequest.self, from: record.payload) {
                    joinRecords[value.deviceID] = value
                }
            case .wrappedKey:
                if record.name.hasPrefix("key.") { heldKeys[record.name] = record }
            case .item:
                ingestItem(record)
            case .deviceItem, .deviceWrappedKey, .devicePublicKey, .deviceJoin:
                continue
            }
        }
        openKeys()
        let gone = recomputeTrust()
        if isOrganiser, phase == .member, !gone.isEmpty { rotationExcluding = (rotationExcluding ?? []).union(gone) }
        changeToken = changes.token
    }

    /// Opens wrapped keys meant for this device from a device it trusts, and then what they open.
    mutating func openKeys() {
        var progress = true
        while progress {
            progress = false
            for (name, record) in heldKeys {
                guard let wrapped = try? FamilyJSON.decoder.decode(FamilyWrappedKey.self, from: record.payload),
                      wrapped.deviceID == deviceID, wrapped.senderDeviceID != deviceID else {
                    heldKeys[name] = nil
                    continue
                }
                // Kept while this phone holds its own key for that epoch: if its claim loses, this is the one to use.
                guard keys[wrapped.epoch] == nil else { continue }
                guard let senderKey = trusted[wrapped.senderDeviceID], let mine = try? deviceKey(),
                      let key = try? wrapped.unwrap(with: mine, deviceID: deviceID, sender: wrapped.senderDeviceID, senderPublicKey: senderKey)
                else { continue }
                keys[key.epoch] = key.rawRepresentation
                heldKeys[name] = nil
                if phase == .joining { phase = .member }
                progress = true
            }
            if progress {
                for record in held.values { ingestItem(record) }
                recomputeTrust()
            }
        }
    }

    /// Opens one item and settles it against this phone's copy.
    mutating func ingestItem(_ record: FamilyCloudRecord) {
        let name = record.name
        guard let epoch = try? FamilyKey.epoch(of: record.payload) else {
            // A box this version can't read the start of: a newer one. Kept, never deleted.
            held[name] = record
            newerVersion.insert(name)
            return
        }
        guard let key = key(for: epoch), let plain = try? key.open(record.payload, recordName: name, recordType: Self.itemType) else {
            held[name] = record
            return
        }
        let incoming: FamilyRecord
        do {
            incoming = try FamilyRecord.decode(plain)
        } catch FamilyModelError.unsupportedVersion, FamilyModelError.unknownKind {
            held[name] = record
            newerVersion.insert(name)
            return
        } catch {
            held[name] = record
            return
        }
        guard incoming.item.recordName == name else { return }
        held[name] = nil
        newerVersion.remove(name)
        if var local = entries[name], local.pending {
            switch FamilyMerge.resolve(local: local.record.stamp, server: incoming.stamp) {
            case .server: entries[name] = Entry(record: incoming, serverTag: record.tag, pending: false)
            case .local:
                local.serverTag = record.tag
                entries[name] = local
            }
        } else {
            entries[name] = Entry(record: incoming, serverTag: record.tag, pending: false)
        }
    }

    /// The approved devices, from the members, once this phone has found itself among them.
    /// Returns the devices that went since last time.
    @discardableResult
    mutating func recomputeTrust() -> Set<UUID> {
        let live = liveDeviceKeys
        if live[deviceID] != nil {
            seenSelf = true
            memberID = members.first { $0.devices.contains { $0.id == deviceID } }?.id
        } else if seenSelf, phase == .member, !leaving {
            end(FamilyRules.removedNotice)
            return []
        } else {
            return []
        }
        let gone = Set(trusted.keys).subtracting(live.keys)
        removedDevices.formUnion(gone)
        trusted = live
        return gone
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
            case .deviceItem, .deviceWrappedKey, .devicePublicKey, .deviceJoin: return 5
            }
        }
        return outbox.values.sorted { (rank($0), $0.name) < (rank($1), $1.name) }
    }

    mutating func outboxSaved(_ saved: FamilyCloudRecord) {
        outbox[saved.name] = nil
        if saved.type == .item { held[saved.name] = saved }
    }

    /// A plain record that already exists: the server's stands.
    mutating func outboxDropped(_ name: String) {
        outbox[name] = nil
    }

    /// Pending items, sealed with the current key, each with the stamp it was sealed at.
    func outgoingItems() throws -> [(record: FamilyCloudRecord, stamp: FamilyMerge.Stamp)] {
        guard let key = currentKey else { return [] }
        return try entries.filter(\.value.pending).sorted { $0.key < $1.key }.map { name, entry in
            let box = try key.seal(entry.record.encoded(), recordName: name, recordType: Self.itemType)
            return (FamilyCloudRecord(name: name, type: .item, payload: box, tag: entry.serverTag), entry.record.stamp)
        }
    }

    mutating func itemSaved(_ saved: FamilyCloudRecord, stamp: FamilyMerge.Stamp) {
        guard var entry = entries[saved.name] else { return }
        entry.serverTag = saved.tag
        // Still waiting if it changed again while the save was out.
        if entry.record.stamp == stamp { entry.pending = false }
        entries[saved.name] = entry
    }

    mutating func deleted(_ name: String) { deletions.remove(name) }
    mutating func participantRemoved(_ reference: String) { participantsToRemove.removeAll { $0 == reference } }
    mutating func synced(at date: Date) { lastSynced = date }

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

    /// Approved devices and their keys, from the live members.
    var liveDeviceKeys: [UUID: Data] {
        var result: [UUID: Data] = [:]
        for member in members where member.role == .adult {
            for device in member.devices { result[device.id] = device.publicKey }
        }
        return result
    }

    // MARK: What the screens show

    func live<T>(_ pick: (FamilyItem) -> T?) -> [(T, FamilyRecord)] {
        entries.values.filter { !$0.record.deleted }.compactMap { entry in pick(entry.record.item).map { ($0, entry.record) } }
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
    public var waitingToSend: Int { entries.values.filter(\.pending).count }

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
