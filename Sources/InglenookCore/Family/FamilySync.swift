import Foundation

// Moves a `FamilyReplica` over a `FamilyTransport`: pull, settle, push (docs/plans/family.md, step 5.5).
// Runs only while Inglenook is unlocked, since the replica is in the vault (rule 10). The app keeps
// one sync going at a time and writes the replica back to the vault when it ends.

/// One record that went to iCloud.
public struct FamilySend: Sendable, Hashable {
    public var type: FamilyCloudRecord.RecordType
    public var bytes: Int
}

public struct FamilySyncReport: Sendable {
    public var sends: [FamilySend] = []
    /// No connection: what is waiting stays waiting.
    public var offline = false
    /// This phone is no longer in a family.
    public var ended = false
    /// The family's space in iCloud isn't there. What was shared is kept for now.
    public var spaceGone = false
    /// iCloud wants to check who this person is first. What is waiting stays waiting.
    public var needsVerification = false

    public init() {}

    public var bytesSent: Int { sends.reduce(0) { $0 + $1.bytes } }

    /// The Sent log's line for this sync (rule 1), or nil when nothing went. CloudKit makes the
    /// requests itself, so no `NetworkGuard` host saw them; this line is how they are listed.
    public func sentLog(at date: Date) -> EgressRecord? {
        guard !sends.isEmpty else { return nil }
        let items = sends.filter { $0.type == .item }.count
        let bells = sends.filter { $0.type == .chatBell }.count
        let others = sends.count - items - bells
        var parts: [String] = []
        if items > 0 { parts.append(items == 1 ? "1 sealed item" : "\(items) sealed items") }
        if others > 0 { parts.append(others == 1 ? "1 key record" : "\(others) key records") }
        if bells > 0 { parts.append("a sign that there is something new in the family chat") }
        return EgressRecord(date: date, host: FamilySync.host, purpose: "Family: " + (parts.count > 2 ? parts.joined(separator: ", ") : parts.joined(separator: " and ")),
                            sources: [.family], bytesSent: bytesSent, outcome: offline || spaceGone || needsVerification ? .failed : .answered)
    }
}

public enum FamilySync {
    /// What the Sent log names as the place it went.
    public static let host = "iCloud (CloudKit)"

    public static let updateNote = "Some of what your family shared needs a newer version of Inglenook. Update Inglenook to see it. Nothing has been lost."

    /// Pulls what changed, settles it with this phone's changes, and pushes what is waiting.
    /// Never throws for a lost connection: the report says so, and everything waits for next time.
    ///
    /// When someone is removed or leaves, the order is fixed: their account comes off the share, then
    /// the new key goes to the devices that stay, then anything else. Nothing is sent before the new
    /// key, since they hold the old one. Each step stays in the replica until it is done.
    ///
    /// While the family's space is gone this only looks for it, and carries on if it is back.
    public static func run(_ replica: inout FamilyReplica, over transport: some FamilyTransport, now: Date = Date()) async -> FamilySyncReport {
        var report = FamilySyncReport()
        if case .ended = replica.phase { report.ended = true; return report }
        if replica.spaceLongGone(at: now) {
            replica.end(FamilyRules.spaceClearedNotice)
            report.ended = true
            return report
        }
        do {
            for _ in 0..<3 {
                try await pull(&replica, transport)
                if case .ended = replica.phase { report.ended = true; return report }
                try await settleShare(&replica, transport)
                if let excluding = replica.rotationDue { try? replica.rotate(excluding: excluding) }
                if replica.mustLeaveSomeoneOut { break }
                guard try await push(&replica, transport, &report) else { continue }
                break
            }
            replica.synced(at: now)
            replica.verificationNeeded(false)
        } catch FamilyTransportError.familyEnded {
            replica.spaceWent(at: now)
            report.spaceGone = true
        } catch FamilyTransportError.needsVerification {
            replica.verificationNeeded(true)
            report.needsVerification = true
        } catch {
            report.offline = true
        }
        return report
    }

    /// Leaves the family from this phone. The organiser's leaving stops it for everyone, so the
    /// screen shows `FamilyRules.stopWarning` first; anyone else's shows `removeWarning`.
    public static func leave(_ replica: inout FamilyReplica, over transport: some FamilyTransport, now: Date = Date()) async throws -> FamilySyncReport {
        if replica.isOrganiser {
            // A space that has gone already is as stopped as it can be.
            do { try await transport.stop() } catch FamilyTransportError.familyEnded {}
            replica.end(FamilyRules.stoppedNotice)
            var report = FamilySyncReport()
            report.ended = true
            return report
        }
        replica.prepareLeave(now: now)
        var report = await run(&replica, over: transport, now: now)
        if report.offline { throw FamilyTransportError.offline }
        if report.needsVerification { throw FamilyTransportError.needsVerification }
        do { try await transport.leave() } catch FamilyTransportError.familyEnded {}
        replica.end(FamilyRules.departure.notice)
        report.ended = true
        return report
    }

    static func pull(_ replica: inout FamilyReplica, _ transport: some FamilyTransport) async throws {
        let looking = replica.spaceGoneSince != nil
        let changes = try await transport.fetchChanges(since: looking ? nil : replica.changeToken)
        if looking, !replica.spaceCameBack(changes) { throw FamilyTransportError.familyEnded }
        replica.ingest(changes)
    }

    /// On the organiser's phone: reads who is on the share when someone is to come off it, or when a
    /// device was approved, to check the account it came in with (`FamilyShareRules`).
    static func settleShare(_ replica: inout FamilyReplica, _ transport: some FamilyTransport) async throws {
        guard replica.mustReadShare else { return }
        do {
            let participants = try await transport.participants()
            // A list with no owner wasn't read properly.
            guard FamilyShareRules.isWhole(participants) else { throw FamilyTransportError.offline }
            let off = replica.readShare(participants)
            if !off.isEmpty { try await transport.removeParticipants(off) }
            replica.tookOffShare(off, from: participants)
        } catch {
            // Tried again at each sync. Only a new key that leaves someone out has to wait for it.
            if replica.mustLeaveSomeoneOut { throw error }
        }
    }

    /// Returns false when another phone changed the keys at the same moment, so the caller pulls
    /// their key and pushes again.
    static func push(_ replica: inout FamilyReplica, _ transport: some FamilyTransport, _ report: inout FamilySyncReport) async throws -> Bool {
        for record in replica.outboxInOrder {
            do {
                let saved = try await transport.save(record)
                report.sends.append(FamilySend(type: record.type, bytes: record.payload.count))
                replica.outboxSaved(saved)
            } catch FamilyTransportError.serverRecordChanged(let server) {
                if server.payload == record.payload {
                    // It went through last time, and only the answer was lost.
                    replica.outboxSaved(server)
                    continue
                }
                if record.name.hasPrefix("epoch.") {
                    replica.lostRotation(record.name)
                    return false
                }
                if record.type == .item {
                    // A resealed item another phone changed first: theirs stands.
                    replica.outboxDropped(record.name)
                    replica.ingestItem(server)
                } else {
                    replica.outboxDropped(record.name)
                }
            }
        }
        for name in replica.deletions.sorted() {
            try await transport.delete(recordNamed: name)
            replica.deleted(name)
        }
        // Items: a conflict is settled and, if this phone's change wins, sent again on the server's tag.
        // One sealed with a key this phone hasn't got yet can't be settled, so its change waits for the key.
        var waiting: Set<String> = []
        for _ in 0..<5 {
            let outgoing = try replica.outgoingItems().filter { !waiting.contains($0.record.name) }
            if outgoing.isEmpty { break }
            for (record, stamp) in outgoing {
                do {
                    let saved = try await transport.save(record)
                    report.sends.append(FamilySend(type: .item, bytes: record.payload.count))
                    replica.itemSaved(saved, stamp: stamp)
                } catch FamilyTransportError.serverRecordChanged(let server) {
                    replica.ingestItem(server)
                    if replica.entries[record.name]?.serverTag != server.tag { waiting.insert(record.name) }
                }
            }
        }
        // Last, so what it is about is there when another phone looks.
        if waiting.isEmpty, let bell = replica.chatBell {
            do {
                let saved = try await transport.save(bell)
                report.sends.append(FamilySend(type: .chatBell, bytes: bell.payload.count))
                replica.chatBellRang(saved)
            } catch FamilyTransportError.serverRecordChanged(let server) {
                replica.chatBellMoved(server)
            }
        }
        return true
    }
}
