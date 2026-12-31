import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// One device's copy of the private "Devices" zone, which keeps one person's own iPhone, iPad and Mac
// in step (stage 3, switched off in this build; approved by Michael on 26 Dec 2026). Plain value
// code on `OwnDeviceState`: it seals what changed here, opens what the others wrote, settles
// conflicts with `OwnDeviceMerge`, and changes the key when a device goes. `OwnDeviceSync` moves it.
//
// It follows the family's replica (`FamilyReplica`) with the same sealing, under the own-device
// labels (`SealedKeyPurpose.ownDevices`) and record types, so nothing opens across the two:
// - The first device to switch on makes the zone's key (epoch 1, or the next after an old one).
// - A new device writes a `DeviceJoin`: its public key, with its name sealed to each approved
//   device. The new device shows a 40-digit code from every approved device's key and its own; an
//   approved one shows all but the last ten digits, which are typed there.
//   Once the person has compared them, an approved device lists the new one (a sealed
//   `approved.<id>` item), wraps the key for it and lists its public key (`DevicePublicKey`).
//   The new device opens the wrapped key only from a device whose key it compared.
// - Removing a device starts a new epoch wrapped only for the devices that stay, and everything
//   is sealed again, so the removed device can't open anything written after.
// - If every approved device is lost, nothing can open the zone: the person restores their
//   encrypted copy and starts again (`startOver`).
//
// It lives in the vault and syncs only while Inglenook is unlocked (rule 10).

public enum OwnDeviceError: Error, Equatable, Sendable {
    case refused(String)
    case notReady(String)
}

/// A device's public key, listed in the zone by the device that approved it. Holds no name.
struct OwnDevicePublicKey: Codable, Sendable, Hashable {
    var deviceID: UUID
    var publicKey: Data

    static func recordName(_ deviceID: UUID) -> String { "device.\(deviceID.uuidString)" }

    var cloudRecord: FamilyCloudRecord {
        FamilyCloudRecord(name: Self.recordName(deviceID), type: .devicePublicKey, payload: FamilyJSON.encode(self))
    }
}

/// A new device's request to keep in step, as stored in the zone. Its name is sealed to each
/// approved device, so Apple sees no name.
public struct OwnDeviceJoin: Codable, Sendable, Hashable {
    public struct Sealed: Codable, Sendable, Hashable {
        public var encapsulatedKey: Data
        public var ciphertext: Data
    }

    public var deviceID: UUID
    public var publicKey: Data
    public var sealed: [UUID: Sealed]

    static func recordName(_ deviceID: UUID) -> String { "join.\(deviceID.uuidString)" }

    /// Not the family's label, so a family join request can't be read as one of these.
    static let info = Data("inglenook-own-devices-join-v1".utf8)

    static func make(deviceID: UUID, publicKey: Data, name: String, to devices: [UUID: Data]) throws -> OwnDeviceJoin {
        let plain = Data(name.utf8)
        var sealed: [UUID: Sealed] = [:]
        for (id, key) in devices {
            let recipient: Curve25519.KeyAgreement.PublicKey
            do { recipient = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: key) } catch { throw FamilyCryptoError.badKey }
            var sender = try HPKE.Sender(recipientKey: recipient, ciphersuite: FamilyKey.wrapSuite, info: info)
            let ciphertext = try sender.seal(plain, authenticating: aad(deviceID: deviceID, publicKey: publicKey, recipient: id))
            sealed[id] = Sealed(encapsulatedKey: sender.encapsulatedKey, ciphertext: ciphertext)
        }
        return OwnDeviceJoin(deviceID: deviceID, publicKey: publicKey, sealed: sealed)
    }

    /// The name sealed to this device, or nil if there is none for it.
    func open(with key: FamilyDeviceKey, as recipientID: UUID) -> String? {
        guard let box = sealed[recipientID],
              var recipient = try? HPKE.Recipient(privateKey: key.privateKey, ciphersuite: FamilyKey.wrapSuite,
                                                  info: Self.info, encapsulatedKey: box.encapsulatedKey),
              let plain = try? recipient.open(box.ciphertext, authenticating: Self.aad(deviceID: deviceID, publicKey: publicKey,
                                                                                         recipient: recipientID))
        else { return nil }
        return OwnDevice.clipped(String(decoding: plain, as: UTF8.self))
    }

    static func aad(deviceID: UUID, publicKey: Data, recipient: UUID) -> Data {
        var data = info
        data.append(Data(deviceID.uuidString.utf8))
        data.append(publicKey)
        data.append(Data(recipient.uuidString.utf8))
        return data
    }

    var cloudRecord: FamilyCloudRecord {
        FamilyCloudRecord(name: Self.recordName(deviceID), type: .deviceJoin, payload: FamilyJSON.encode(self))
    }
}

/// A device waiting on an approved one: "Sam's iPad wants to keep in step".
public struct OwnDevicePendingJoin: Sendable, Hashable, Identifiable {
    public var deviceID: UUID
    public var publicKey: Data
    public var name: String
    public var id: UUID { deviceID }

    public var title: String { "\(name) wants to keep in step" }
}

extension OwnDeviceState {
    /// The most devices one person keeps in step.
    public static let maxDevices = 10

    static var itemType: String { SealedZoneKind.ownDevices.itemType.rawValue }
    static func approvedName(_ id: UUID) -> String { "approved.\(id.uuidString)" }
    static func wrappedKeyName(epoch: UInt32, device: UUID) -> String { "key.\(epoch).\(device.uuidString)" }
    static func epochClaimName(_ epoch: UInt32) -> String { "epoch.\(epoch)" }

    func deviceKey() throws -> FamilyDeviceKey { try FamilyDeviceKey(rawRepresentation: deviceKeyRaw) }

    /// This device's public key, 32 bytes.
    public var publicKey: Data { (try? deviceKey().publicKey) ?? Data() }

    public var isInStep: Bool { phase == .member }

    // MARK: Starting

    /// The first device: makes the key for the next epoch, lists itself, and wraps the key for
    /// itself. Nothing is sent until the sync pushes it.
    mutating func found() throws {
        let key = FamilyKey(epoch: highestEpoch + 1)
        let mine = try deviceKey()
        keys = [key.epoch: key.rawRepresentation]
        highestEpoch = key.epoch
        phase = .member
        adopted = true
        founding = true
        setup.stage = .settled
        queue(FamilyCloudRecord(name: Self.epochClaimName(key.epoch), type: .deviceWrappedKey, payload: Data("{}".utf8)))
        queue(Self.cloudRecord(try key.wrap(forDevice: deviceID, publicKey: mine.publicKey, by: mine, senderDeviceID: deviceID,
                                            purpose: .ownDevices)))
        queue(OwnDevicePublicKey(deviceID: deviceID, publicKey: mine.publicKey).cloudRecord)
        writeDevice(OwnDevice(id: deviceID, name: deviceName, publicKey: mine.publicKey))
        recomputeTrust()
    }

    /// Another device founded at the same moment and its claim won: this one joins it instead.
    mutating func lostFounding() {
        founding = false
        keys = [:]
        phase = .starting
        adopted = false
        seenSelf = false
        devices = [:]
        sections = [:]
        setup = SetupState()
        trusted = [:]
        outbox = [:]
    }

    /// Every device that could approve this one is lost: makes a new key and starts the zone again
    /// from this device's vault. What the lost devices sealed can't be opened, so it is replaced.
    /// Any other device still in step has to switch off and on again. The screen asks first.
    public mutating func startOver() throws {
        guard phase != .member else { throw OwnDeviceError.refused("This device is in step already.") }
        for id in zoneDeviceKeys.keys { deletions.insert(OwnDevicePublicKey.recordName(id)) }
        for id in joins.keys where id != deviceID { deletions.insert(OwnDeviceJoin.recordName(id)) }
        deletions.insert(OwnDeviceJoin.recordName(deviceID))
        outbox = outbox.filter { $0.value.type != .deviceJoin }
        joinSealedTo = nil
        zoneDeviceKeys = [:]
        joins = [:]
        heldKeys = [:]
        trusted = [:]
        devices = [:]
        sections = [:]
        seenSelf = false
        try found()
    }

    // MARK: Joining

    /// The code this device shows while it waits, once it has read the approved devices' keys.
    public var safetyCode: String? {
        guard phase == .joining, !zoneDeviceKeys.isEmpty else { return nil }
        return try? FamilySafetyCode.display(for: Array(zoneDeviceKeys.values) + [publicKey], purpose: .ownDevices)
    }

    /// The person taps that the code here matches the other device's. Only then will this device
    /// open a key from one of those devices. Refused if the keys changed since the code was shown.
    @discardableResult
    public mutating func confirmSafetyCode(_ shown: String) -> Bool {
        guard let code = safetyCode, Self.digits(code) == Self.digits(shown) else { return false }
        trusted = zoneDeviceKeys
        openKeys()
        return true
    }

    /// Writes this device's request, sealed to the approved devices listed now, and again if the
    /// list changed.
    mutating func queueJoinIfNeeded() throws {
        guard phase == .joining, !zoneDeviceKeys.isEmpty, joinSealedTo != Set(zoneDeviceKeys.keys) else { return }
        let join = try OwnDeviceJoin.make(deviceID: deviceID, publicKey: publicKey, name: deviceName, to: zoneDeviceKeys)
        queue(join.cloudRecord)
        joinSealedTo = Set(zoneDeviceKeys.keys)
    }

    /// Requests on an approved device.
    public var pendingJoins: [OwnDevicePendingJoin] {
        guard phase == .member, let key = try? deviceKey() else { return [] }
        let approved = liveDevices
        return joins.values.compactMap { join in
            guard approved[join.deviceID] == nil, !codeTries.isSpent(for: join.deviceID), join.publicKey.count == FamilyDevice.publicKeyLength,
                  let name = join.open(with: key, as: deviceID) else { return nil }
            return OwnDevicePendingJoin(deviceID: join.deviceID, publicKey: join.publicKey, name: name.isEmpty ? "A device" : name)
        }.sorted { ($0.name, $0.deviceID.uuidString) < ($1.name, $1.deviceID.uuidString) }
    }

    /// The whole code for a request, from every approved device's key and the new one. Not public:
    /// the screen shows only part of it (`codeToCompare`).
    func safetyCode(for join: OwnDevicePendingJoin) -> String? {
        try? FamilySafetyCode.display(for: Array(liveDevices.values) + [join.publicKey], purpose: .ownDevices)
    }

    /// Approves a new device once the person has compared the code on both. `typed` is the last ten
    /// digits, read from the new device: they must end this device's code for that request. A wrong
    /// try is counted here, so keep this state when it throws too (`checkTyped`).
    public mutating func approve(_ join: OwnDevicePendingJoin, typed: String) throws {
        guard phase == .member, let key = currentKey else { throw OwnDeviceError.notReady("This device isn't in step yet.") }
        guard join.deviceID != deviceID, liveDevices[join.deviceID] == nil else {
            throw OwnDeviceError.refused("That device is in step already.")
        }
        try checkTyped(typed, for: join)
        guard liveDevices.count < Self.maxDevices else {
            throw OwnDeviceError.refused("You have \(Self.maxDevices) devices in step already. Remove one first.")
        }
        writeDevice(OwnDevice(id: join.deviceID, name: join.name, publicKey: join.publicKey))
        queue(Self.cloudRecord(try key.wrap(forDevice: join.deviceID, publicKey: join.publicKey, by: deviceKey(),
                                            senderDeviceID: deviceID, purpose: .ownDevices)))
        queue(OwnDevicePublicKey(deviceID: join.deviceID, publicKey: join.publicKey).cloudRecord)
        deletions.insert(OwnDeviceJoin.recordName(join.deviceID))
        joins[join.deviceID] = nil
        recomputeTrust()
    }

    /// Turns a request down. The device can ask again by switching off and on.
    public mutating func decline(_ join: OwnDevicePendingJoin) {
        deletions.insert(OwnDeviceJoin.recordName(join.deviceID))
        joins[join.deviceID] = nil
    }

    static func digits(_ code: String) -> String { code.filter(\.isNumber) }

    // MARK: Removing

    /// Takes another device out. The key changes at the next sync, wrapped only for the devices
    /// that stay, and everything is sealed again, so it can't open anything written after.
    public mutating func remove(_ id: UUID) throws {
        guard phase == .member else { throw OwnDeviceError.notReady("This device isn't in step yet.") }
        guard id != deviceID else { throw OwnDeviceError.refused("To take this device out, switch keeping in step off here.") }
        guard let entry = devices[Self.approvedName(id)], !entry.deleted else {
            throw OwnDeviceError.notReady("That device isn't in step.")
        }
        writeDevice(entry.device, deleted: true)
        deletions.insert(OwnDevicePublicKey.recordName(id))
        rotationExcluding = (rotationExcluding ?? []).union([id])
        recomputeTrust()
    }

    /// Before switching off here: this device comes off the list. The others change the key.
    mutating func prepareLeave() {
        guard phase == .member, let entry = devices[Self.approvedName(deviceID)] else { return }
        writeDevice(entry.device, deleted: true)
        deletions.insert(OwnDevicePublicKey.recordName(deviceID))
    }

    /// Switching off here, with this device's own removal on its way.
    var isLeaving: Bool {
        guard let mine = devices[Self.approvedName(deviceID)] else { return false }
        return mine.deleted && mine.pending && mine.deviceID == deviceID
    }

    /// Wipes the zone's keys and copies from this device. The vault's own contents stay.
    mutating func stop(_ notice: String) {
        self = OwnDeviceState(deviceID: deviceID, deviceKeyRaw: Data(), deviceName: deviceName)
        phase = .stopped(notice)
    }

    static let removedNotice = "This device was taken out of keeping in step by another of your devices. What it holds stays here. Switch off and on to ask again."
    static let zoneGoneNotice = "Your devices' space in iCloud is gone, so this device has stopped keeping in step. What it holds stays here. Switch off and on to start again."

    // MARK: Changing the key

    mutating func rotate(excluding gone: Set<UUID>, local: [OwnDeviceSection: Data]) throws {
        guard let current = currentKey else { throw OwnDeviceError.notReady("This device has no key.") }
        let stay = liveDevices.filter { !gone.contains($0.key) }
        guard !stay.isEmpty, current.epoch < .max else { throw OwnDeviceError.refused("No device would be left in step.") }
        let next = FamilyKey(epoch: max(current.epoch, highestEpoch) + 1)
        let mine = try deviceKey()
        keys[next.epoch] = next.rawRepresentation
        highestEpoch = next.epoch
        // Claim the epoch first: if another device changed the key at the same moment, its claim
        // wins and this one takes its key instead (`lostRotation`).
        queue(FamilyCloudRecord(name: Self.epochClaimName(next.epoch), type: .deviceWrappedKey, payload: Data("{}".utf8)))
        for id in stay.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            queue(Self.cloudRecord(try next.wrap(forDevice: id, publicKey: stay[id]!, by: mine, senderDeviceID: deviceID,
                                                 purpose: .ownDevices)))
        }
        // Everything is sealed again under the new key, with the same stamps.
        for name in devices.keys { devices[name]?.pending = true }
        for (name, entry) in sections {
            var resealed = entry
            if !entry.pending, !entry.deleted {
                guard let section = OwnDeviceSection(recordName: name),
                      let body = entry.arrivedWaiting ? entry.arrived : entry.zone ?? local[section] else { continue }
                resealed.body = body
            }
            resealed.pending = true
            sections[name] = resealed
        }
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

    /// Another device claimed the same epoch first: drop this device's key for it, and take theirs
    /// at the next pull. If this one was leaving devices out, it changes the key again after.
    mutating func lostRotation(_ claim: String) {
        guard let epoch = UInt32(claim.dropFirst("epoch.".count)) else { return }
        keys[epoch] = nil
        outbox = outbox.filter { !$0.key.hasPrefix("key.\(epoch).") && $0.key != claim && $0.value.type != .deviceItem }
        if !claimedExcluding.isEmpty { rotationExcluding = claimedExcluding }
        claimedExcluding = []
        openKeys()
    }

    /// After an update, opens the parts this version now knows that an older one could only hold.
    /// One that is still too new is held again.
    mutating func openHeldSections() {
        guard phase == .member else { return }
        let known = held.values.filter { newerVersion.contains($0.name) && OwnDeviceSection(recordName: $0.name) != nil }
        for record in known.sorted(by: { $0.name < $1.name }) { ingestItem(record) }
        openSetup()
    }

    // MARK: Noting what changed here

    /// Notes each part of the vault that changed here since it was last noted or taken in, with a
    /// counter one past the last this device saw. Only what was changed here goes: the rest is as
    /// the zone has it. Parts held from a newer version wait.
    mutating func noteLocal(_ local: [OwnDeviceSection: Data], now: Date = Date()) {
        guard phase == .member, adopted else { return }
        for section in OwnDeviceSection.allCases {
            let name = section.recordName
            let data = local[section]
            let digest = OwnDeviceMerge.digest(data)
            let entry = sections[name]
            if newerVersion.contains(name) || entry?.unreadable == true || entry?.arrivedWaiting == true { continue }
            if let entry {
                if entry.localDigest != nil, entry.localDigest == digest { continue }
                if data == nil, entry.deleted { continue }
            } else if data == nil {
                continue
            }
            var body = data
            if let data, let entry, !entry.deleted, let zone = entry.zone {
                let sending = OwnDeviceMerge.sending(data, view: entry.view ?? zone, zone: zone)
                if Vault.sameJSON(sending, zone) {
                    // The zone has it all: in step, whatever was waiting before.
                    sections[name]?.localDigest = digest
                    sections[name]?.view = data == zone ? nil : data
                    sections[name]?.pending = false
                    sections[name]?.body = nil
                    sections[name]?.noted = nil
                    if let counter = entry.zoneCounter, let device = entry.zoneDevice {
                        sections[name]?.counter = counter
                        sections[name]?.deviceID = device
                    }
                    continue
                }
                body = sending
            }
            if let entry, entry.pending, entry.body == body {
                sections[name]?.localDigest = digest
                sections[name]?.noted = data
                continue
            }
            let deleted = data == nil
            // Kept by later edits, for a device that has only seen the delete.
            let revives: UInt64? = deleted ? nil : entry?.deleted == true ? entry?.counter : entry?.revivedFrom
            sections[name] = SectionEntry(counter: (entry?.counter ?? 0) + 1, deviceID: deviceID, deleted: deleted,
                                          revivedFrom: revives, serverTag: entry?.serverTag, pending: true, body: body,
                                          localDigest: digest)
            sections[name]?.zone = entry?.zone
            sections[name]?.zoneCounter = entry?.zoneCounter
            sections[name]?.zoneDevice = entry?.zoneDevice
            sections[name]?.view = entry?.view
            sections[name]?.noted = data
            sections[name]?.changedAt = now
        }
    }

    mutating func writeDevice(_ device: OwnDevice, deleted: Bool = false) {
        let name = Self.approvedName(device.id)
        let existing = devices[name]
        devices[name] = DeviceEntry(device: device, counter: (existing?.counter ?? 0) + 1, deviceID: deviceID, deleted: deleted,
                                    serverTag: existing?.serverTag, pending: true)
    }

    mutating func queue(_ record: FamilyCloudRecord) { outbox[record.name] = record }

    static func cloudRecord(_ wrapped: FamilyWrappedKey) -> FamilyCloudRecord {
        FamilyCloudRecord(name: wrappedKeyName(epoch: wrapped.epoch, device: wrapped.deviceID), type: .deviceWrappedKey,
                          payload: FamilyJSON.encode(wrapped))
    }

    // MARK: Taking in what came

    /// Takes in a fetch: public keys, requests and keys first, then items, so a new device opens
    /// everything in one go. Record types that aren't this zone's, such as the family's, are ignored.
    mutating func ingest(_ changes: FamilyChanges) {
        // This device's public key taken off the zone means another device removed it. The list
        // saying so is sealed with a key this device is no longer given, so this is how it knows.
        if phase == .member, seenSelf, !isLeaving, changes.deletions.contains(OwnDevicePublicKey.recordName(deviceID)) {
            stop(Self.removedNotice)
            return
        }
        for name in changes.deletions {
            if name.hasPrefix("device."), let id = UUID(uuidString: String(name.dropFirst("device.".count))) { zoneDeviceKeys[id] = nil }
            if name.hasPrefix("join."), let id = UUID(uuidString: String(name.dropFirst("join.".count))) { joins[id] = nil }
            heldKeys[name] = nil
        }
        let order: [FamilyCloudRecord.RecordType] = [.devicePublicKey, .deviceJoin, .deviceWrappedKey, .deviceItem]
        let ours = changes.records.filter { order.contains($0.type) }
        for record in ours.sorted(by: { order.firstIndex(of: $0.type)! < order.firstIndex(of: $1.type)! }) {
            switch record.type {
            case .devicePublicKey:
                if let value = try? FamilyJSON.decoder.decode(OwnDevicePublicKey.self, from: record.payload),
                   record.name == OwnDevicePublicKey.recordName(value.deviceID), value.publicKey.count == FamilyDevice.publicKeyLength {
                    zoneDeviceKeys[value.deviceID] = value.publicKey
                }
            case .deviceJoin:
                if let value = try? FamilyJSON.decoder.decode(OwnDeviceJoin.self, from: record.payload),
                   record.name == OwnDeviceJoin.recordName(value.deviceID) {
                    joins[value.deviceID] = value
                }
            case .deviceWrappedKey:
                if record.name.hasPrefix("key.") { heldKeys[record.name] = record }
                if record.name.hasPrefix("epoch."), let epoch = UInt32(record.name.dropFirst("epoch.".count)) {
                    highestEpoch = max(highestEpoch, epoch)
                }
            case .deviceItem:
                ingestItem(record)
            case .item, .wrappedKey, .deviceKey, .joinRequest, .chatBell:
                continue
            }
        }
        openKeys()
        let gone = recomputeTrust()
        // After the approved devices are known, since only one of them may have written it.
        openSetup()
        // The device with the lowest id changes the key when one goes, so it happens once, unless
        // the device that removed it already plans to.
        if phase == .member, !gone.isEmpty, rotationExcluding == nil,
           liveDevices.keys.min(by: { $0.uuidString < $1.uuidString }) == deviceID {
            rotationExcluding = gone
        }
        changeToken = changes.token
    }

    /// Opens wrapped keys meant for this device from a device it trusts, and then what they open.
    mutating func openKeys() {
        var progress = true
        while progress {
            progress = false
            for (name, record) in heldKeys {
                guard let wrapped = try? FamilyJSON.decoder.decode(FamilyWrappedKey.self, from: record.payload),
                      wrapped.deviceID == deviceID, wrapped.senderDeviceID != deviceID,
                      name == Self.wrappedKeyName(epoch: wrapped.epoch, device: wrapped.deviceID) else {
                    heldKeys[name] = nil
                    continue
                }
                guard keys[wrapped.epoch] == nil else { continue }
                guard let senderKey = trusted[wrapped.senderDeviceID], let mine = try? deviceKey(),
                      let key = try? wrapped.unwrap(with: mine, deviceID: deviceID, sender: wrapped.senderDeviceID,
                                                    senderPublicKey: senderKey, purpose: .ownDevices)
                else { continue }
                keys[key.epoch] = key.rawRepresentation
                highestEpoch = max(highestEpoch, key.epoch)
                heldKeys[name] = nil
                if phase == .joining || phase == .starting { phase = .member }
                progress = true
            }
            if progress {
                for record in held.values.sorted(by: { $0.name < $1.name }) { ingestItem(record) }
                recomputeTrust()
            }
        }
    }

    /// Opens one item and settles it against this device's copy. Only items sealed with the
    /// current key are taken in: one sealed with a key since replaced came from before the key
    /// changed, or from a device that was removed, and is held until it is sealed again.
    mutating func ingestItem(_ record: FamilyCloudRecord) {
        let name = record.name
        // The setup is opened on its own, once the approved devices are known (`openSetup`).
        if name == SetupRecord.name {
            held[name] = record
            return
        }
        let section = OwnDeviceSection(recordName: name)
        let isDevice = name.hasPrefix("approved.")
        guard section != nil || isDevice else {
            // A part a newer version keeps in step. Kept, never deleted.
            held[name] = record
            if name.hasPrefix("section.") { newerVersion.insert(name) }
            return
        }
        guard let boxEpoch = try? FamilyKey.epoch(of: record.payload) else {
            held[name] = record
            newerVersion.insert(name)
            return
        }
        guard let current = epoch, boxEpoch == current, let key = key(for: boxEpoch),
              let plain = try? key.open(record.payload, recordName: name, recordType: Self.itemType) else {
            held[name] = record
            if let current = epoch, boxEpoch < current { takeTag(record) }
            return
        }
        let item: OwnDeviceItem
        do {
            item = try OwnDeviceItem.decode(plain)
        } catch OwnDeviceItem.Problem.newerVersion {
            held[name] = record
            newerVersion.insert(name)
            return
        } catch {
            held[name] = record
            return
        }
        held[name] = nil
        newerVersion.remove(name)
        if isDevice {
            mergeDevice(name, item, tag: record.tag)
        } else {
            mergeSection(name, item, tag: record.tag)
        }
    }

    /// A stale copy in the zone: this device's next save goes over it.
    mutating func takeTag(_ record: FamilyCloudRecord) {
        if sections[record.name] != nil { sections[record.name]?.serverTag = record.tag }
        if devices[record.name] != nil { devices[record.name]?.serverTag = record.tag }
    }

    /// Settles a copy of one part from the zone. A newer one waits to be combined with what the vault
    /// holds (`OwnDeviceSync.applyArrivals`), and a change waiting to be sent from here is noted again
    /// after that, on top of it.
    mutating func mergeSection(_ name: String, _ item: OwnDeviceItem, tag: String?) {
        guard var local = sections[name] else {
            sections[name] = SectionEntry(counter: item.counter, deviceID: item.deviceID, deleted: item.deleted,
                                          revivedFrom: item.revivedFrom, serverTag: tag, arrived: item.body, arrivedWaiting: true)
            sections[name]?.arrivedAt = item.at
            return
        }
        local.serverTag = tag
        if local.stamp == item.stamp {
            local.wasSaved()
            sections[name] = local
            return
        }
        let isNewer: Bool
        if local.deleted || item.deleted {
            isNewer = OwnDeviceMerge.resolve(local: local.stamp, server: item.stamp) == .server
        } else if let seen = local.newestSeen {
            isNewer = seen != item.stamp && OwnDeviceMerge.resolve(local: seen, server: item.stamp) == .server
            // The zone went back to an older copy: what it had last is sent again.
            if !isNewer, seen != item.stamp, !local.pending, !local.arrivedWaiting {
                if let zone = local.zone {
                    local.pending = true
                    local.body = zone
                } else {
                    local.localDigest = nil
                }
            }
        } else {
            isNewer = true
        }
        if isNewer {
            local.counter = item.counter
            local.deviceID = item.deviceID
            local.deleted = item.deleted
            local.revivedFrom = item.revivedFrom
            local.pending = false
            local.body = nil
            local.noted = nil
            local.arrived = item.body
            local.arrivedWaiting = true
            local.arrivedAt = item.at
            local.unreadable = false
        } else if local.deleted, !local.pending, !local.arrivedWaiting {
            local.pending = true
        }
        sections[name] = local
    }

    mutating func mergeDevice(_ name: String, _ item: OwnDeviceItem, tag: String?) {
        guard let body = item.body, let device = try? JSONDecoder().decode(OwnDevice.self, from: body),
              name == Self.approvedName(device.id), device.publicKey.count == FamilyDevice.publicKeyLength else { return }
        let incoming = DeviceEntry(device: device, counter: item.counter, deviceID: item.deviceID, deleted: item.deleted,
                                   serverTag: tag, pending: false)
        guard var local = devices[name] else {
            devices[name] = incoming
            return
        }
        if local.stamp == incoming.stamp {
            local.serverTag = tag
            local.pending = false
            devices[name] = local
            return
        }
        switch OwnDeviceMerge.resolve(local: local.stamp, server: incoming.stamp) {
        case .server: devices[name] = incoming
        case .local:
            local.serverTag = tag
            local.pending = true
            devices[name] = local
        }
    }

    /// The approved devices, once this device has found itself among them. Returns those that
    /// went since last time. Not finding itself any more, once it had, means it was removed.
    @discardableResult
    mutating func recomputeTrust() -> Set<UUID> {
        // Taking itself out: the change is on its way, so not finding itself isn't a removal.
        if isLeaving { return [] }
        let live = liveDevices
        if live[deviceID] != nil {
            seenSelf = true
        } else if seenSelf, phase == .member {
            stop(Self.removedNotice)
            return []
        } else {
            return []
        }
        let gone = Set(trusted.keys).subtracting(live.keys)
        trusted = live
        return gone
    }

    // MARK: Pushing

    /// Plain records to write: epoch claims first, then wrapped keys, public keys, requests and resealed items.
    var outboxInOrder: [FamilyCloudRecord] {
        func rank(_ record: FamilyCloudRecord) -> Int {
            if record.name.hasPrefix("epoch.") { return 0 }
            switch record.type {
            case .deviceWrappedKey: return 1
            case .devicePublicKey: return 2
            case .deviceJoin: return 3
            default: return 4
            }
        }
        return outbox.values.sorted { (rank($0), $0.name) < (rank($1), $1.name) }
    }

    mutating func outboxSaved(_ saved: FamilyCloudRecord) {
        outbox[saved.name] = nil
        if saved.type == .deviceItem { held[saved.name] = saved }
    }

    mutating func outboxDropped(_ name: String) { outbox[name] = nil }
    mutating func deleted(_ name: String) { deletions.remove(name) }

    /// Waiting items, sealed with the current key, each with the stamp it was sealed at. A part
    /// too large to send is left out with a reason, and stays on this device.
    mutating func outgoingItems() -> [(record: FamilyCloudRecord, stamp: FamilyMerge.Stamp)] {
        guard let key = currentKey else { return [] }
        var out: [(FamilyCloudRecord, FamilyMerge.Stamp)] = []
        for (name, entry) in devices.filter(\.value.pending).sorted(by: { $0.key < $1.key }) {
            let item = OwnDeviceItem(counter: entry.counter, deviceID: entry.deviceID, deleted: entry.deleted, revivedFrom: nil,
                                     body: FamilyJSON.encode(entry.device))
            guard let box = try? key.seal(item.encoded(), recordName: name, recordType: Self.itemType) else { continue }
            out.append((FamilyCloudRecord(name: name, type: .deviceItem, payload: box, tag: entry.serverTag), entry.stamp))
        }
        for (name, entry) in sections.filter(\.value.pending).sorted(by: { $0.key < $1.key }) {
            let item = OwnDeviceItem(counter: entry.counter, deviceID: entry.deviceID, deleted: entry.deleted,
                                     revivedFrom: entry.revivedFrom, body: entry.deleted ? nil : entry.body, at: entry.changedAt)
            guard let box = try? key.seal(item.encoded(), recordName: name, recordType: Self.itemType) else { continue }
            guard box.count <= OwnDeviceItem.maxSealedBytes else {
                let size = ByteCountFormatter.string(fromByteCount: Int64(box.count), countStyle: .file)
                refused[name] = "Too large to keep in step (\(size)). It stays on this device."
                continue
            }
            refused[name] = nil
            out.append((FamilyCloudRecord(name: name, type: .deviceItem, payload: box, tag: entry.serverTag), entry.stamp))
        }
        return out
    }

    mutating func itemSaved(_ saved: FamilyCloudRecord, stamp: FamilyMerge.Stamp) {
        held[saved.name] = nil
        if var entry = devices[saved.name] {
            entry.serverTag = saved.tag
            if entry.stamp == stamp { entry.pending = false }
            devices[saved.name] = entry
        }
        if var entry = sections[saved.name] {
            entry.serverTag = saved.tag
            if entry.stamp == stamp { entry.wasSaved() }
            sections[saved.name] = entry
        }
    }

    // MARK: Taking arrivals into the vault

    /// Parts that arrived and wait to go into the vault, with their bytes (nil for a delete).
    public var arrivals: [(section: OwnDeviceSection, body: Data?)] {
        sections.filter(\.value.arrivedWaiting).sorted { $0.key < $1.key }.compactMap { name, entry in
            OwnDeviceSection(recordName: name).map { ($0, entry.arrived) }
        }
    }

    /// What arrived is in the vault. `view` is how the vault would hold it with nothing changed here,
    /// and `here` is what it holds. Where the two differ, the difference is sent at the next sync.
    mutating func arrivalApplied(_ section: OwnDeviceSection, view: Data?, here: Data?) {
        guard var entry = sections[section.recordName] else { return }
        entry.zone = entry.arrived
        entry.zoneCounter = entry.counter
        entry.zoneDevice = entry.deviceID
        entry.view = view == entry.arrived ? nil : view
        entry.arrivedWaiting = false
        entry.arrived = nil
        entry.arrivedAt = nil
        entry.unreadable = false
        let inStep = view == here || view.flatMap { view in here.map { Vault.sameJSON(view, $0) } } ?? false
        entry.localDigest = inStep ? OwnDeviceMerge.digest(here) : nil
        if inStep { entry.changedAt = nil }
        sections[section.recordName] = entry
    }

    /// With the money lock on this device compares its bills as if neither copy had a price.
    mutating func holdBackPrices() {
        let name = OwnDeviceSection.due.recordName
        guard let entry = sections[name], let held = entry.view ?? entry.zone,
              let value = try? JSONSerialization.jsonObject(with: held),
              let plain = try? JSONSerialization.data(withJSONObject: Vault.withoutPrices(value), options: [.sortedKeys]),
              !Vault.sameJSON(plain, held) else { return }
        sections[name]?.view = plain
        // Compared again, whatever it was before.
        if !entry.pending { sections[name]?.localDigest = nil }
    }

    /// Something was combined here that the other devices haven't seen, so another sync is due.
    public var hasCombined: Bool {
        phase == .member && (setup.needsSend(epoch: epoch) || sections.contains { name, entry in
            entry.localDigest == nil && !entry.arrivedWaiting && !entry.pending && !entry.deleted && !newerVersion.contains(name)
        })
    }

    mutating func arrivalRefused(_ section: OwnDeviceSection) {
        sections[section.recordName]?.unreadable = true
    }

    // MARK: Keys

    var currentKey: FamilyKey? {
        guard let epoch else { return nil }
        return key(for: epoch)
    }

    func key(for epoch: UInt32) -> FamilyKey? {
        keys[epoch].flatMap { try? FamilyKey(epoch: epoch, rawRepresentation: $0) }
    }

    /// The epoch of the key this device seals with now.
    public var epoch: UInt32? { keys.keys.max() }

    /// Approved devices and their public keys.
    var liveDevices: [UUID: Data] {
        var result: [UUID: Data] = [:]
        for entry in devices.values where !entry.deleted { result[entry.device.id] = entry.device.publicKey }
        return result
    }

    // MARK: What the screen shows

    /// This device and the others in step, this one first, then by name.
    public var approvedDevices: [OwnDevice] {
        devices.values.filter { !$0.deleted }.map(\.device)
            .sorted { ($0.id == deviceID ? 0 : 1, $0.name, $0.id.uuidString) < ($1.id == deviceID ? 0 : 1, $1.name, $1.id.uuidString) }
    }

    public var otherDevices: [OwnDevice] { approvedDevices.filter { $0.id != deviceID } }

    /// Changes made here and not sent yet.
    public var waitingToSend: Int {
        sections.values.filter(\.pending).count + devices.values.filter(\.pending).count + (setup.needsSend(epoch: epoch) ? 1 : 0)
    }

    /// Parts held because this version can't read them. Never deleted, never shown as empty.
    public var updateNote: String? {
        let unreadable = sections.values.contains(where: \.unreadable)
        return newerVersion.isEmpty && !unreadable ? nil : OwnDeviceSync.updateNote
    }

    /// Why parts weren't sent, one line each.
    public var refusedReasons: [String] {
        refused.sorted { $0.key < $1.key }.map { name, reason in
            let part = OwnDeviceSection(recordName: name)?.rawValue ?? name
            return "\(part): \(reason)"
        }
    }

    /// Words for the stopped state, or nil.
    public var stoppedNotice: String? {
        if case .stopped(let notice) = phase { return notice }
        return nil
    }
}
