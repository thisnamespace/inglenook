import Foundation

// Moves one device's `OwnDeviceState` over its private "Devices" zone: note what changed here,
// pull, settle, push (stage 3, switched off in this build). Runs only while Inglenook is unlocked,
// since the state is in the vault (rule 10): after unlocking, on coming back to the foreground, and
// on Sync now. The app keeps one sync going at a time, takes in what arrived
// (`applyArrivals`), writes the Sent log line, and saves the vault.

public struct OwnDeviceSyncReport: Sendable {
    public var sends: [FamilySend] = []
    /// No connection, or signed out of iCloud: what is waiting stays waiting.
    public var offline = false
    /// The zone isn't there yet: the app makes it and syncs again.
    public var zoneMissing = false
    /// This device has stopped keeping in step (removed, or the zone is gone).
    public var stopped = false

    public init() {}

    public var bytesSent: Int { sends.reduce(0) { $0 + $1.bytes } }

    /// The Sent log's line for this sync (rule 1), sizes only, or nil when nothing went. CloudKit
    /// makes the requests itself, so no `NetworkGuard` host saw them; this line is how they are listed.
    public func sentLog(at date: Date) -> EgressRecord? {
        guard !sends.isEmpty else { return nil }
        let items = sends.filter { $0.type == .deviceItem }.count
        let others = sends.count - items
        var parts: [String] = []
        if items > 0 { parts.append(items == 1 ? "1 sealed item" : "\(items) sealed items") }
        if others > 0 { parts.append(others == 1 ? "1 key record" : "\(others) key records") }
        return EgressRecord(date: date, host: OwnDeviceSync.host, purpose: "Your devices: " + parts.joined(separator: " and "),
                            sources: [.ownDevices], bytesSent: bytesSent, outcome: offline ? .failed : .answered)
    }
}

public enum OwnDeviceSync {
    /// What the Sent log names as the place it went.
    public static let host = FamilySync.host

    public static let updateNote = "Some of what your other devices keep needs a newer version of Inglenook. Update Inglenook on this device to see it. Nothing has been lost."

    /// Notes what changed in `local` (this vault's `ownDeviceRecords()`), pulls what changed in the
    /// zone, settles it, and pushes what is waiting. Never throws for a lost connection or a signed
    /// out account: the report says offline, and everything waits for next time.
    public static func run(_ state: inout OwnDeviceState, local: [OwnDeviceSection: Data], setup: SetupValues? = nil,
                           over transport: some SealedZoneTransport, now: Date = Date()) async -> OwnDeviceSyncReport {
        var report = OwnDeviceSyncReport()
        if case .stopped = state.phase { report.stopped = true; return report }
        do {
            state.openHeldSections()
            state.noteLocal(local, now: now)
            for _ in 0..<3 {
                try await pull(&state, transport)
                if case .stopped = state.phase { report.stopped = true; return report }
                if state.phase == .starting {
                    if state.zoneDeviceKeys.isEmpty { try state.found() } else { state.phase = .joining }
                }
                if state.phase == .joining { try state.queueJoinIfNeeded() }
                if state.phase == .member, !state.adopted, state.seenSelf { state.adopted = true }
                state.noteLocal(local, now: now)
                if let setup { state.noteSetup(setup, now: now) }
                if let excluding = state.rotationExcluding, state.phase == .member {
                    try? state.rotate(excluding: excluding, local: local)
                }
                guard try await push(&state, transport, &report) else { continue }
                state.founding = false
                break
            }
            state.lastSynced = now
        } catch SealedTransportError.familyEnded {
            if state.phase == .starting || state.phase == .joining {
                report.zoneMissing = true
            } else {
                state.stop(OwnDeviceState.zoneGoneNotice)
                report.stopped = true
            }
        } catch {
            report.offline = true
        }
        return report
    }

    /// Switching off on this device: it takes itself off the list, so the others change the key.
    /// Returns false when the zone couldn't be reached; this device stops anyway, and another
    /// device can remove it.
    @discardableResult
    public static func leave(_ state: inout OwnDeviceState, over transport: some SealedZoneTransport) async -> (reached: Bool, report: OwnDeviceSyncReport) {
        var report = OwnDeviceSyncReport()
        guard state.phase == .member else { return (true, report) }
        do {
            try await pull(&state, transport)
            guard state.phase == .member else { return (true, report) }
            state.prepareLeave()
            _ = try await push(&state, transport, &report)
            return (true, report)
        } catch {
            report.offline = true
            return (false, report)
        }
    }

    /// Combines what arrived with what the vault holds, part by part, so nothing entered on either
    /// device is dropped (`OwnDeviceCombine`). It compares with the vault as it is now, so a change
    /// made while the sync was out counts too. A part the vault refuses is held, never lost, and
    /// tried again next time. What was combined here is sent by the next sync, which is due at once
    /// if `OwnDeviceState.hasCombined`. Returns the parts taken in.
    @discardableResult
    public static func applyArrivals(to vault: inout Vault, now: Date = Date()) -> [OwnDeviceSection] {
        guard var state = vault.ownDevices else { return [] }
        if vault.moneyLock != nil { state.holdBackPrices() }
        let arrivals = state.arrivals
        guard !arrivals.isEmpty, let fresh = try? Vault.fresh.ownDeviceRecords() else { return [] }
        // Left out while the parts go in: each one reads and writes the whole vault.
        vault.ownDevices = nil
        defer { vault.ownDevices = state }

        guard let held = try? vault.ownDeviceRecords() else { return [] }
        var quiet: [OwnDeviceSection: Data] = [:]
        var changedHere: [OwnDeviceSection] = []
        for (section, body) in arrivals {
            guard let entry = state.sections[section.recordName] else { continue }
            guard let body else {
                // Taken away on another device: back to how a new install has it.
                do {
                    try vault.applyOwnDeviceArrival(section, body: nil)
                    let here = try vault.ownDeviceRecords()[section]
                    state.arrivalApplied(section, view: here, here: here)
                } catch {
                    state.arrivalRefused(section)
                }
                continue
            }
            let before = entry.view ?? entry.zone ?? fresh[section]
            if let before, let here = held[section], Vault.sameJSON(before, here) {
                quiet[section] = asHeldHere(body, entry)
            } else {
                changedHere.append(section)
            }
        }

        var applied: [OwnDeviceSection] = []
        // Nothing was changed here in these, so they go in as they came: together, or one at a time
        // when one of them doesn't fit.
        func take(_ parts: [OwnDeviceSection: Data]) -> Bool {
            var next = vault
            do {
                for (section, body) in parts where section == .skills { try next.applyOwnDeviceArrival(section, body: body) }
                try next.applyOwnDeviceRecords(parts.filter { $0.key != .skills })
                let after = try next.ownDeviceRecords()
                vault = next
                for section in parts.keys { state.arrivalApplied(section, view: after[section], here: after[section]) }
                applied += parts.keys
                return true
            } catch {
                return false
            }
        }
        if !quiet.isEmpty, !take(quiet) {
            for (section, body) in quiet where !take([section: body]) { state.arrivalRefused(section) }
        }
        // People first: what else was entered here names them.
        for section in changedHere.sorted(by: { ($0 == .profiles ? 0 : 1, $0.rawValue) < ($1 == .profiles ? 0 : 1, $1.rawValue) }) {
            if combine(section, in: &vault, state: &state, fresh: fresh, now: now) { applied.append(section) } else { state.arrivalRefused(section) }
        }
        return applied.sorted { $0.rawValue < $1.rawValue }
    }

    /// The other device's changes made to what this one held when they were last in step. The same as
    /// what arrived, unless this device holds the part in its own way, as it does a skill that waits here.
    private static func asHeldHere(_ body: Data, _ entry: OwnDeviceState.SectionEntry) -> Data {
        guard let zone = entry.zone, let view = entry.view, let base = JSONValue(data: zone), let mine = JSONValue(data: view),
              let theirs = JSONValue(data: body) else { return body }
        var combine = OwnDeviceCombine(mineWins: true)
        return combine.combine(base: base, mine: mine, theirs: theirs)?.data ?? body
    }

    /// One part changed on both. Detail by detail first, and entry by entry if that doesn't fit the vault.
    private static func combine(_ section: OwnDeviceSection, in vault: inout Vault, state: inout OwnDeviceState,
                                fresh: [OwnDeviceSection: Data], now: Date) -> Bool {
        guard let entry = state.sections[section.recordName], let body = entry.arrived else { return false }
        let joining = entry.zone == nil
        let arrived = asHeldHere(body, entry)
        guard let base = JSONValue(data: entry.view ?? entry.zone ?? fresh[section]), let theirs = JSONValue(data: arrived) else { return false }
        // A change not noted yet was made just now. When joining, what the others already share stays.
        let mineWins = !joining && (entry.changedAt ?? now) >= (entry.arrivedAt ?? .distantPast)

        for whole in [false, true] {
            var next = vault
            if section == .profiles, joining { next.takeOwner(from: theirs) }
            var here: Data?
            // The same thing entered on both takes one identifier, everywhere it is named, and is then
            // combined as one. A few rounds, since one can be inside another: a set, then what's in it.
            for _ in 0..<6 {
                guard let records = try? next.ownDeviceRecords(), let mine = JSONValue(data: records[section]) else { return false }
                var combine = OwnDeviceCombine(mineWins: mineWins, joining: joining, whole: whole)
                here = combine.combine(base: base, mine: mine, theirs: theirs)?.data
                guard !combine.twins.isEmpty, let renamed = try? next.renaming(combine.twins) else { break }
                next = renamed
            }
            guard let here else { return false }
            do {
                // How the vault would hold it with nothing changed here, to tell what is still to send.
                var untouched = next
                try untouched.applyOwnDeviceArrival(section, body: arrived)
                try next.applyOwnDeviceArrival(section, body: here)
                state.arrivalApplied(section, view: try untouched.ownDeviceRecords()[section], here: try next.ownDeviceRecords()[section])
                vault = next
                return true
            } catch {
                continue
            }
        }
        return false
    }

    static func pull(_ state: inout OwnDeviceState, _ transport: some SealedZoneTransport) async throws {
        let changes = try await transport.fetchChanges(since: state.changeToken)
        state.ingest(changes)
    }

    /// Returns false when another device changed the key at the same moment, so the caller pulls
    /// its key and pushes again.
    static func push(_ state: inout OwnDeviceState, _ transport: some SealedZoneTransport, _ report: inout OwnDeviceSyncReport) async throws -> Bool {
        for record in state.outboxInOrder {
            do {
                let saved = try await transport.save(record)
                report.sends.append(FamilySend(type: record.type, bytes: record.payload.count))
                state.outboxSaved(saved)
            } catch SealedTransportError.serverRecordChanged(let server) {
                if record.name.hasPrefix("epoch.") {
                    if state.founding { state.lostFounding() } else { state.lostRotation(record.name) }
                    return false
                }
                state.outboxDropped(record.name)
                if record.type == .deviceItem { state.ingestItem(server) }
            }
        }
        for name in state.deletions.sorted() {
            try await transport.delete(recordNamed: name)
            state.deleted(name)
        }
        // Items: a conflict is settled and, if this device's change wins, sent again on the server's tag.
        for _ in 0..<5 {
            let outgoing = state.outgoingItems()
            if outgoing.isEmpty { break }
            for (record, stamp) in outgoing {
                do {
                    let saved = try await transport.save(record)
                    report.sends.append(FamilySend(type: .deviceItem, bytes: record.payload.count))
                    state.itemSaved(saved, stamp: stamp)
                } catch SealedTransportError.serverRecordChanged(let server) {
                    state.ingestItem(server)
                }
            }
        }
        // The setup, merged with the server's copy and sent again when another device wrote first.
        for _ in 0..<5 {
            guard let going = state.outgoingSetup() else { break }
            do {
                let saved = try await transport.save(going.record)
                report.sends.append(FamilySend(type: .deviceItem, bytes: going.record.payload.count))
                state.setupSaved(saved, digest: going.digest, epoch: going.epoch)
            } catch SealedTransportError.serverRecordChanged(let server) {
                state.ingestItem(server)
                state.openSetup()
            }
        }
        return true
    }
}
