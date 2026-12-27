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
        // No `ConnectorID` names this channel yet (the plan's `.ownDevices` is the lead's to add in
        // Connectors.swift); the purpose says where it went.
        return EgressRecord(date: date, host: OwnDeviceSync.host, purpose: "Your devices: " + parts.joined(separator: " and "),
                            sources: [], bytesSent: bytesSent, outcome: offline ? .failed : .answered)
    }
}

public enum OwnDeviceSync {
    /// What the Sent log names as the place it went.
    public static let host = FamilySync.host

    public static let updateNote = "Some of what your other devices keep needs a newer version of Inglenook. Update Inglenook on this device to see it. Nothing has been lost."

    /// Notes what changed in `local` (this vault's `ownDeviceRecords()`), pulls what changed in the
    /// zone, settles it, and pushes what is waiting. Never throws for a lost connection or a signed
    /// out account: the report says offline, and everything waits for next time.
    public static func run(_ state: inout OwnDeviceState, local: [OwnDeviceSection: Data], over transport: some SealedZoneTransport,
                           now: Date = Date()) async -> OwnDeviceSyncReport {
        var report = OwnDeviceSyncReport()
        if case .stopped = state.phase { report.stopped = true; return report }
        do {
            state.noteLocal(local)
            for _ in 0..<3 {
                try await pull(&state, transport)
                if case .stopped = state.phase { report.stopped = true; return report }
                if state.phase == .starting {
                    if state.zoneDeviceKeys.isEmpty { try state.found() } else { state.phase = .joining }
                }
                if state.phase == .joining { try state.queueJoinIfNeeded() }
                if state.phase == .member, !state.adopted, state.seenSelf { state.adopted = true }
                state.noteLocal(local)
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

    /// Takes what arrived into the vault, part by part. A part the vault refuses is held, never
    /// lost, and tried again next time. A part the person changed while the sync was out keeps
    /// their change, which is sent next. Pass the `local` the sync was given.
    /// Returns the parts that changed here.
    @discardableResult
    public static func applyArrivals(to vault: inout Vault, syncedFrom local: [OwnDeviceSection: Data]? = nil) -> [OwnDeviceSection] {
        guard var state = vault.ownDevices else { return [] }
        let arrivals = state.arrivals
        guard !arrivals.isEmpty else { return [] }
        let now = (try? vault.ownDeviceRecords()) ?? [:]
        var applied: [OwnDeviceSection] = []
        for (section, body) in arrivals {
            if let local, now[section] != local[section] {
                state.changedDuringSync(section)
                continue
            }
            do {
                try vault.applyOwnDeviceArrival(section, body: body)
                applied.append(section)
            } catch {
                state.arrivalRefused(section)
            }
        }
        let after = (try? vault.ownDeviceRecords()) ?? [:]
        for section in applied { state.arrivalApplied(section, localDigest: OwnDeviceMerge.digest(after[section])) }
        vault.ownDevices = state
        return applied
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
        return true
    }
}
