import Foundation

// The setup record's way in and out of the zone, and into the vault. The merging is in `SetupBook.swift`.

extension OwnDeviceState {
    /// Opens the zone's setup record, if it is sealed with the current key and written by an approved device,
    /// and merges it. Anything else stays held: a forged or foreign one doesn't open, an old one changes
    /// nothing, and one from a newer version waits, unsaid.
    mutating func openSetup() {
        guard let record = held[SetupRecord.name] else { return }
        setup.serverTag = record.tag
        guard phase == .member, let current = epoch, (try? FamilyKey.epoch(of: record.payload)) == current,
              let key = key(for: current),
              let plain = try? key.open(record.payload, recordName: SetupRecord.name, recordType: Self.itemType),
              let incoming = try? JSONDecoder().decode(SetupRecord.self, from: plain),
              liveDevices[incoming.from] != nil else { return }
        // A newer version's copy is left in the zone as it is.
        guard incoming.version <= SetupRecord.currentVersion else {
            setup.sentDigest = setup.book.digest
            setup.sentEpoch = current
            return
        }
        held[SetupRecord.name] = nil
        setup.book.merge(incoming.book)
        var theirs = incoming.book
        theirs.prune()
        setup.sentDigest = theirs.digest == setup.book.digest ? setup.book.digest : nil
        setup.sentEpoch = current
    }

    /// The record to send, when the zone doesn't have this book.
    func outgoingSetup() -> (record: FamilyCloudRecord, digest: Data, epoch: UInt32)? {
        guard phase == .member, setup.needsSend(epoch: epoch), let current = epoch, let key = currentKey,
              let plain = try? JSONEncoder().encode(SetupRecord(from: deviceID, book: setup.book)),
              let box = try? key.seal(plain, recordName: SetupRecord.name, recordType: Self.itemType),
              box.count <= OwnDeviceItem.maxSealedBytes else { return nil }
        return (FamilyCloudRecord(name: SetupRecord.name, type: .deviceItem, payload: box, tag: setup.serverTag), setup.book.digest, current)
    }

    mutating func setupSaved(_ saved: FamilyCloudRecord, digest: Data, epoch: UInt32) {
        setup.serverTag = saved.tag
        setup.sentDigest = digest
        setup.sentEpoch = epoch
        held[SetupRecord.name] = nil
    }

    /// Notes what was changed here in the setup, once this device is in step.
    mutating func noteSetup(_ local: SetupValues, now: Date = Date()) {
        guard phase == .member, adopted else { return }
        // A record that is there and can't be opened yet is waited for.
        if setup.stage == .waiting, setup.book.entries.isEmpty, held[SetupRecord.name] != nil { return }
        setup.note(local.values, fresh: Vault.fresh.setupValues().values, by: deviceID, now: now)
    }

    /// This device was set up already, and so was the group: the person is to choose.
    public var isChoosingSetup: Bool { phase == .member && setup.stage == .choosing }
}

/// "Which setup do you want to keep?": the other devices, when one was last used, and what would change here.
public struct SetupChoice: Sendable, Equatable {
    public var others: [String]
    public var othersLastUsed: Date?
    public var changes: [String]
}

extension Vault {
    public func setupChoice() -> SetupChoice? {
        guard let state = ownDevices, state.isChoosingSetup else { return nil }
        let others = state.otherDevices
        let used = others.compactMap { state.setup.book.seen[$0.id.uuidString] }.max()
        let local = setupValues().values
        var theirs: [String: JSONValue] = [:]
        for (name, entry) in state.setup.book.entries where local[name] != nil && local[name] != entry.value {
            // A key this device has and the others don't stays either way.
            if name.hasPrefix(SetupBook.keyPrefix), entry.value == .null { continue }
            theirs[name] = entry.value
        }
        return SetupChoice(others: others.map(\.name), othersLastUsed: used.map { Date(timeIntervalSince1970: Double($0) / 1000) },
                           changes: theirs.keys.sorted().map { SetupWords.line($0, from: local[$0] ?? .null, to: theirs[$0] ?? .null) })
    }

    /// The person's answer. The setup not kept is set aside for 7 days.
    /// - Parameter needing: sources this device can't switch on without the person (`SetupNeeds`).
    public mutating func chooseSetup(keepMine: Bool, needing: Set<ConnectorID> = [], now: Date = Date()) {
        guard var state = ownDevices, state.isChoosingSetup else { return }
        let aside = state.setup.choose(keepMine: keepMine, local: setupValues().values, by: state.deviceID, now: now)
        ownDevices = state
        var kept = aside
        if !keepMine {
            // Every key this device had, shared or not, so going back knows which ones came from the others.
            for kind in BrainKind.allCases where kind.needsAPIKey {
                kept[SetupBook.keyPrefix + kind.rawValue] = ownBrainKey(for: kind).map { JSONValue.string($0) } ?? .null
            }
        }
        setupHere.aside = SetupAside(at: now, wasThisDevice: !keepMine, values: kept)
        _ = OwnDeviceSync.applySetup(to: &self, needing: needing, now: now)
    }

    /// Puts back the setup that was set aside. How this device was: it stops syncing first, so only it changes,
    /// its own keys come back and those it only got from the others go. How the others were: in a group it is
    /// the newest change, so every device follows.
    public mutating func goBackSetup(needing: Set<ConnectorID> = [], now: Date = Date()) {
        guard let aside = setupHere.aside, !aside.isExpired(at: now) else { return }
        let removed = setupKeysGoingBackRemoves
        if aside.wasThisDevice { ownDevices = nil }
        applySetup(aside.values.filter { !$0.key.hasPrefix(SetupBook.keyPrefix) }, needing: needing)
        // A null never takes a key away by itself: only one that came from the others goes, and only here.
        for kind in BrainKind.allCases where kind.needsAPIKey {
            if case .string(let key)? = aside.values[SetupBook.keyPrefix + kind.rawValue] { setBrainKey(key, for: kind) }
        }
        for kind in removed { setBrainKey(nil, for: kind) }
        setupHere.aside = nil
        if var state = ownDevices {
            state.noteSetup(setupValues(), now: now)
            ownDevices = state
        }
    }

    /// The AI keys going back would remove from this device: it had none before, and has the one the others sent.
    public var setupKeysGoingBackRemoves: [BrainKind] {
        guard let aside = setupHere.aside, aside.wasThisDevice else { return [] }
        return BrainKind.allCases.filter { kind in
            let name = SetupBook.keyPrefix + kind.rawValue
            guard aside.values[name] == .null, let key = ownBrainKey(for: kind) else { return false }
            return aside.fromGroup[name] == OwnDeviceMerge.digest(Data(key.utf8))
        }
    }

    /// Notes a setting changed here, with when. Nothing to do until this device is in step.
    public mutating func noteSetupChange(now: Date = Date()) {
        guard var state = ownDevices, state.phase == .member else { return }
        state.noteSetup(setupValues(), now: now)
        ownDevices = state
    }

    public mutating func expireSetupAside(now: Date = Date()) {
        if setupHere.aside?.isExpired(at: now) == true { setupHere.aside = nil }
    }
}

extension OwnDeviceSync {
    /// Takes the group's newer settings into the vault. Returns a line for what changed here, such as
    /// "Changed on Sam's iPhone: Photos is now Read only", or nothing.
    @discardableResult
    public static func applySetup(to vault: inout Vault, needing: Set<ConnectorID> = [], now: Date = Date()) -> [String] {
        vault.expireSetupAside(now: now)
        guard var state = vault.ownDevices, state.phase == .member, state.setup.stage == .settled else { return [] }
        // A change made here since the last look is noted first, so it isn't written over.
        state.noteSetup(vault.setupValues(), now: now)
        let before = vault.setupValues().values
        var changed: [String: UUID] = [:]
        // Twice: whether keys are shared decides whether this device has keys to take in.
        for _ in 0..<2 {
            let local = vault.setupValues().values
            let incoming = state.setup.incoming(local)
            if incoming.isEmpty { break }
            vault.applySetup(incoming, needing: needing)
            // Which keys came from the others, for going back.
            for (name, value) in incoming where name.hasPrefix(SetupBook.keyPrefix) {
                if case .string(let key) = value, vault.setupHere.aside?.wasThisDevice == true {
                    vault.setupHere.aside?.fromGroup[name] = OwnDeviceMerge.digest(Data(key.utf8))
                }
            }
            let after = vault.setupValues().values
            for name in incoming.keys {
                if let value = after[name] { state.setup.mine[name] = value }
                if after[name] != before[name], let by = state.setup.book.entries[name]?.device { changed[name] = by }
            }
            state.noteSetup(vault.setupValues(), now: now)
        }
        let announce = !state.setup.arriving
        state.setup.arriving = false
        vault.ownDevices = state
        guard announce else { return [] }
        let after = vault.setupValues().values
        return Set(changed.values).sorted { $0.uuidString < $1.uuidString }.compactMap { device in
            guard device != state.deviceID else { return nil }
            let names = changed.filter { $0.value == device }.keys.sorted()
            guard let first = names.first, let name = state.approvedDevices.first(where: { $0.id == device })?.name else { return nil }
            let line = SetupWords.line(first, from: before[first] ?? .null, to: after[first] ?? .null)
            let more = names.count > 1 ? ", and \(names.count - 1) more" : ""
            return "Changed on \(name): \(line)\(more)"
        }
    }
}

#if DEBUG
extension Vault {
    /// "-InglenookSeedSetup choose" or "finish", in a UI test's throwaway vault only: Sam's iPad in step with Sam's
    /// iPhone, asking which setup to keep, or with sources to finish and a setup set aside. Invented (rule 7).
    public mutating func seedSharedSetup(choosing: Bool, now: Date = Date()) {
        var state = OwnDeviceState(deviceName: "Sam's iPad")
        state.phase = .member
        state.adopted = true
        state.seenSelf = true
        state.keys = [1: FamilyKey(epoch: 1).rawRepresentation]
        let phone = UUID()
        state.writeDevice(OwnDevice(id: state.deviceID, name: "Sam's iPad", publicKey: state.publicKey))
        state.writeDevice(OwnDevice(id: phone, name: "Sam's iPhone", publicKey: FamilyDeviceKey().publicKey))
        let time = SetupState.milliseconds(now)
        for id in [ConnectorID.photos, .calendar] {
            state.setup.book.entries["source.\(id.rawValue).access"] = SetupEntry(value: .string(AccessLevel.read.rawValue), at: time, device: phone)
        }
        state.setup.book.seen[phone.uuidString] = time - 3_600_000
        state.setup.stage = choosing ? .choosing : .settled
        ownDevices = state
        if !choosing {
            setupHere.aside = SetupAside(at: now, wasThisDevice: true, values: [:])
        }
    }
}
#endif
