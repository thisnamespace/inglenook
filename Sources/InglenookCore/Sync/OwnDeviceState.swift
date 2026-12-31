import Foundation

/// One person's own devices kept in step, as this device holds it in the vault (stage 3, switched
/// off in this build). Nil until the user switches it on. It belongs to this device, so an
/// encrypted copy never carries it (`Vault.forAnotherDevice`).
///
/// This is only what is kept. The logic is in `OwnDeviceReplica.swift`, the merging in
/// `OwnDeviceMerge.swift`, and the moving in `OwnDeviceSync`. Every field after the first three is
/// decoded leniently, so a vault from before any of them opens.
public struct OwnDeviceState: Codable, Sendable, Equatable {
    public enum Phase: Codable, Sendable, Equatable {
        /// Switched on, and not yet in iCloud: the first sync finds out whether another device is there.
        case starting
        /// Another device is in step already: this one waits for it to approve, showing the code.
        case joining
        /// In step: holds the key and syncs.
        case member
        /// Taken out by another device, or the zone is gone. Holds no key, only the words to show.
        case stopped(String)
    }

    /// One part of the vault (`OwnDeviceSection`) as this device last saw it in the zone.
    struct SectionEntry: Codable, Sendable, Equatable {
        var counter: UInt64
        var deviceID: UUID
        var deleted: Bool
        var revivedFrom: UInt64?
        /// The server's change tag as this device last saw it.
        var serverTag: String?
        /// This device's change, waiting to be sent, and its bytes.
        var pending: Bool
        var body: Data?
        /// What the vault held for this part when it was last noted or taken in, as a digest, so
        /// a change made here shows as a different digest. Nil until noted.
        var localDigest: Data?
        /// This part as the zone last had it, sent from here or taken in, and that copy's stamp.
        var zone: Data?
        var zoneCounter: UInt64?
        var zoneDevice: UUID?
        /// What this vault held when it was last in step with `zone`, where that differs, as a skill
        /// approved on one device and waiting on another does. What is here now is compared with
        /// it, so only what was changed here is sent.
        var view: Data?
        /// What the vault held when the waiting change was noted, which is its `view` once it is sent.
        var noted: Data?
        /// When this device noted its change, so the later of two changes to one detail is kept.
        var changedAt: Date?
        /// Another device's change, waiting to be combined with what the vault holds. `arrivedWaiting`
        /// with no body is a delete: the part goes back to empty.
        var arrived: Data?
        var arrivedWaiting: Bool
        /// When the other device noted what arrived.
        var arrivedAt: Date?
        /// The vault refused what arrived (`OwnDeviceSectionError`): held, never lost, tried again
        /// at each sync, and changes made here to this part wait rather than replace it.
        var unreadable: Bool

        init(counter: UInt64, deviceID: UUID, deleted: Bool = false, revivedFrom: UInt64? = nil, serverTag: String? = nil,
             pending: Bool = false, body: Data? = nil, localDigest: Data? = nil, arrived: Data? = nil,
             arrivedWaiting: Bool = false, unreadable: Bool = false) {
            self.counter = counter
            self.deviceID = deviceID
            self.deleted = deleted
            self.revivedFrom = revivedFrom
            self.serverTag = serverTag
            self.pending = pending
            self.body = body
            self.localDigest = localDigest
            self.arrived = arrived
            self.arrivedWaiting = arrivedWaiting
            self.unreadable = unreadable
        }

        var stamp: FamilyMerge.Stamp {
            FamilyMerge.Stamp(counter: counter, deviceID: deviceID, deleted: deleted, revivedFrom: revivedFrom)
        }

        /// The newest copy this device has seen: what waits to be taken in, or what it is in step with.
        var newestSeen: FamilyMerge.Stamp? {
            if arrivedWaiting { return stamp }
            guard let zoneCounter, let zoneDevice else { return nil }
            return FamilyMerge.Stamp(counter: zoneCounter, deviceID: zoneDevice)
        }

        /// The zone has this device's copy, as it was sent.
        mutating func wasSaved() {
            guard pending else { return }
            // Sealed again under a new key while something newer waits to go into the vault: that
            // is still compared with what the vault was last in step with.
            if !arrivedWaiting {
                zone = body
                zoneCounter = counter
                zoneDevice = deviceID
                if deleted { view = nil } else if let noted { view = noted == body ? nil : noted }
            }
            noted = nil
            pending = false
            body = nil
            changedAt = nil
        }
    }

    /// One approved device, as the sealed `approved.<id>` item says.
    struct DeviceEntry: Codable, Sendable, Equatable {
        var device: OwnDevice
        var counter: UInt64
        var deviceID: UUID
        var deleted: Bool
        var serverTag: String?
        var pending: Bool

        var stamp: FamilyMerge.Stamp { FamilyMerge.Stamp(counter: counter, deviceID: deviceID, deleted: deleted) }
    }

    /// This device's id in the zone.
    public var deviceID: UUID
    /// This device's private key (`FamilyDeviceKey.rawRepresentation`), never synced.
    public var deviceKeyRaw: Data
    /// CloudKit's change token for the "Devices" zone.
    public var changeToken: Data?

    /// What this device is called on the others, such as "Sam's iPad".
    public var deviceName: String = ""
    public internal(set) var phase: Phase = .starting
    /// The zone's keys by epoch. Only approved devices hold them.
    var keys: [UInt32: Data] = [:]
    /// The highest epoch claimed in the zone, so a device starting again claims the next one.
    var highestEpoch: UInt32 = 0
    /// Approved devices' public keys: from the code while joining, then from the approved list.
    var trusted: [UUID: Data] = [:]
    /// Public keys listed in the zone (`DevicePublicKey`), which a joining device's code is worked out from.
    var zoneDeviceKeys: [UUID: Data] = [:]
    /// Join requests seen in the zone.
    var joins: [UUID: OwnDeviceJoin] = [:]
    /// The approved devices this device's join request was sealed to.
    var joinSealedTo: Set<UUID>?
    /// Wrapped keys not opened yet.
    var heldKeys: [String: FamilyCloudRecord] = [:]
    var devices: [String: DeviceEntry] = [:]
    var sections: [String: SectionEntry] = [:]
    /// Items this device can't open yet (no key for their epoch, or an epoch since replaced) or
    /// can't read (a newer version). Kept as they came, never deleted.
    var held: [String: FamilyCloudRecord] = [:]
    public internal(set) var newerVersion: Set<String> = []
    /// Plain records to write: epoch claims, wrapped keys, public keys and the join request.
    var outbox: [String: FamilyCloudRecord] = [:]
    var deletions: Set<String> = []
    /// Devices to leave out of the next key.
    var rotationExcluding: Set<UUID>?
    var claimedExcluding: Set<UUID> = []
    /// Has seen itself among the approved devices, so not seeing itself any more means it was removed.
    var seenSelf = false
    /// Has taken in what the zone held once approved. Until then nothing here is noted as a change,
    /// so a new device's empty parts never replace what the others have.
    var adopted = false
    /// Where this device stands with the group's setup (`SetupBook`).
    var setup = SetupState()
    /// Parts that couldn't be sent, by section, with the reason (too large).
    public internal(set) var refused: [String: String] = [:]
    public internal(set) var lastSynced: Date?
    /// Wrong tries at typing a new device's code (`TypedCode`).
    var codeTries = CodeTries()
    /// Set while this device's claim to found the zone is on its way. Not kept: a claim that
    /// outlives a sync went through.
    var founding = false

    public init(deviceID: UUID = UUID(), deviceKeyRaw: Data = FamilyDeviceKey().rawRepresentation, changeToken: Data? = nil,
                deviceName: String = "") {
        self.deviceID = deviceID
        self.deviceKeyRaw = deviceKeyRaw
        self.changeToken = changeToken
        self.deviceName = OwnDevice.clipped(deviceName)
    }

    enum CodingKeys: String, CodingKey {
        case deviceID, deviceKeyRaw, changeToken, deviceName, phase, keys, highestEpoch, trusted, zoneDeviceKeys, joins, joinSealedTo
        case heldKeys, devices, sections, held, newerVersion, outbox, deletions, rotationExcluding, claimedExcluding
        case seenSelf, adopted, refused, lastSynced, codeTries, setup
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deviceID = try c.decode(UUID.self, forKey: .deviceID)
        deviceKeyRaw = try c.decode(Data.self, forKey: .deviceKeyRaw)
        changeToken = try? c.decodeIfPresent(Data.self, forKey: .changeToken)
        deviceName = (try? c.decodeIfPresent(String.self, forKey: .deviceName)) ?? ""
        phase = (try? c.decodeIfPresent(Phase.self, forKey: .phase)) ?? .starting
        keys = (try? c.decodeIfPresent([UInt32: Data].self, forKey: .keys)) ?? [:]
        highestEpoch = (try? c.decodeIfPresent(UInt32.self, forKey: .highestEpoch)) ?? 0
        trusted = (try? c.decodeIfPresent([UUID: Data].self, forKey: .trusted)) ?? [:]
        zoneDeviceKeys = (try? c.decodeIfPresent([UUID: Data].self, forKey: .zoneDeviceKeys)) ?? [:]
        joins = (try? c.decodeIfPresent([UUID: OwnDeviceJoin].self, forKey: .joins)) ?? [:]
        joinSealedTo = try? c.decodeIfPresent(Set<UUID>.self, forKey: .joinSealedTo)
        heldKeys = (try? c.decodeIfPresent([String: FamilyCloudRecord].self, forKey: .heldKeys)) ?? [:]
        devices = (try? c.decodeIfPresent([String: DeviceEntry].self, forKey: .devices)) ?? [:]
        sections = (try? c.decodeIfPresent([String: SectionEntry].self, forKey: .sections)) ?? [:]
        held = (try? c.decodeIfPresent([String: FamilyCloudRecord].self, forKey: .held)) ?? [:]
        newerVersion = (try? c.decodeIfPresent(Set<String>.self, forKey: .newerVersion)) ?? []
        outbox = (try? c.decodeIfPresent([String: FamilyCloudRecord].self, forKey: .outbox)) ?? [:]
        deletions = (try? c.decodeIfPresent(Set<String>.self, forKey: .deletions)) ?? []
        rotationExcluding = try? c.decodeIfPresent(Set<UUID>.self, forKey: .rotationExcluding)
        claimedExcluding = (try? c.decodeIfPresent(Set<UUID>.self, forKey: .claimedExcluding)) ?? []
        seenSelf = (try? c.decodeIfPresent(Bool.self, forKey: .seenSelf)) ?? false
        adopted = (try? c.decodeIfPresent(Bool.self, forKey: .adopted)) ?? false
        refused = (try? c.decodeIfPresent([String: String].self, forKey: .refused)) ?? [:]
        lastSynced = try? c.decodeIfPresent(Date.self, forKey: .lastSynced)
        codeTries = (try? c.decodeIfPresent(CodeTries.self, forKey: .codeTries)) ?? CodeTries()
        // One in step before there was a shared setup has nothing to choose.
        setup = (try? c.decodeIfPresent(SetupState.self, forKey: .setup)) ?? SetupState(stage: phase == .member ? .settled : .waiting)
        // A device that thought it was in step but has no key would sync nothing: it asks again
        // instead, from the start, and the zone's copy wins over nothing.
        if phase == .member, keys.isEmpty {
            phase = .starting
            seenSelf = false
            adopted = false
            sections = [:]
            devices = [:]
            setup = SetupState()
            changeToken = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(deviceID, forKey: .deviceID)
        try c.encode(deviceKeyRaw, forKey: .deviceKeyRaw)
        try c.encodeIfPresent(changeToken, forKey: .changeToken)
        try c.encode(deviceName, forKey: .deviceName)
        try c.encode(phase, forKey: .phase)
        try c.encode(keys, forKey: .keys)
        try c.encode(highestEpoch, forKey: .highestEpoch)
        try c.encode(trusted, forKey: .trusted)
        try c.encode(zoneDeviceKeys, forKey: .zoneDeviceKeys)
        try c.encode(joins, forKey: .joins)
        try c.encodeIfPresent(joinSealedTo, forKey: .joinSealedTo)
        try c.encode(heldKeys, forKey: .heldKeys)
        try c.encode(devices, forKey: .devices)
        try c.encode(sections, forKey: .sections)
        try c.encode(held, forKey: .held)
        try c.encode(newerVersion, forKey: .newerVersion)
        try c.encode(outbox, forKey: .outbox)
        try c.encode(deletions, forKey: .deletions)
        try c.encodeIfPresent(rotationExcluding, forKey: .rotationExcluding)
        try c.encode(claimedExcluding, forKey: .claimedExcluding)
        try c.encode(seenSelf, forKey: .seenSelf)
        try c.encode(adopted, forKey: .adopted)
        try c.encode(refused, forKey: .refused)
        try c.encodeIfPresent(lastSynced, forKey: .lastSynced)
        try c.encode(codeTries, forKey: .codeTries)
        try c.encode(setup, forKey: .setup)
    }
}

/// One approved device, as the others see it. Its name travels only sealed.
public struct OwnDevice: Codable, Sendable, Hashable, Identifiable {
    public static let maxNameLength = 60

    public var id: UUID
    public var name: String
    public var publicKey: Data

    public init(id: UUID, name: String, publicKey: Data) {
        self.id = id
        self.name = Self.clipped(name)
        self.publicKey = publicKey
    }

    static func clipped(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength))
    }
}
