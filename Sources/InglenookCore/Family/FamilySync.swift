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

    public init() {}

    public var bytesSent: Int { sends.reduce(0) { $0 + $1.bytes } }

    /// The Sent log's line for this sync (rule 1), or nil when nothing went. CloudKit makes the
    /// requests itself, so no `NetworkGuard` host saw them; this line is how they are listed.
    public func sentLog(at date: Date) -> EgressRecord? {
        guard !sends.isEmpty else { return nil }
        let items = sends.filter { $0.type == .item }.count
        let others = sends.count - items
        var parts: [String] = []
        if items > 0 { parts.append(items == 1 ? "1 sealed item" : "\(items) sealed items") }
        if others > 0 { parts.append(others == 1 ? "1 key record" : "\(others) key records") }
        return EgressRecord(date: date, host: FamilySync.host, purpose: "Family: " + parts.joined(separator: " and "),
                            sources: [.family], bytesSent: bytesSent, outcome: offline ? .failed : .answered)
    }
}

public enum FamilySync {
    /// What the Sent log names as the place it went.
    public static let host = "iCloud (CloudKit)"

    public static let updateNote = "Some of what your family shared needs a newer version of Inglenook. Update Inglenook to see it. Nothing has been lost."

    /// Pulls what changed, settles it with this phone's changes, and pushes what is waiting.
    /// Never throws for a lost connection: the report says so, and everything waits for next time.
    public static func run(_ replica: inout FamilyReplica, over transport: some FamilyTransport, now: Date = Date()) async -> FamilySyncReport {
        var report = FamilySyncReport()
        if case .ended = replica.phase { report.ended = true; return report }
        do {
            for _ in 0..<3 {
                try await pull(&replica, transport)
                if case .ended = replica.phase { report.ended = true; return report }
                if let excluding = replica.rotationExcluding, replica.phase == .member {
                    try? replica.rotate(excluding: excluding)
                }
                guard try await push(&replica, transport, &report) else { continue }
                break
            }
            for reference in replica.participantsToRemove {
                try await transport.removeParticipant(reference)
                replica.participantRemoved(reference)
            }
            replica.synced(at: now)
        } catch FamilyTransportError.familyEnded {
            replica.end(FamilyRules.removedNotice)
            report.ended = true
        } catch {
            report.offline = true
        }
        return report
    }

    /// Leaves the family from this phone. The organiser's leaving stops it for everyone, so the
    /// screen shows `FamilyRules.stopWarning` first; anyone else's shows `removeWarning`.
    public static func leave(_ replica: inout FamilyReplica, over transport: some FamilyTransport, now: Date = Date()) async throws -> FamilySyncReport {
        if replica.isOrganiser {
            try await transport.stop()
            replica.end(FamilyRules.stoppedNotice)
            var report = FamilySyncReport()
            report.ended = true
            return report
        }
        replica.prepareLeave(now: now)
        var report = await run(&replica, over: transport, now: now)
        if report.offline { throw FamilyTransportError.offline }
        try await transport.leave()
        replica.end(FamilyRules.departure.notice)
        report.ended = true
        return report
    }

    static func pull(_ replica: inout FamilyReplica, _ transport: some FamilyTransport) async throws {
        let changes = try await transport.fetchChanges(since: replica.changeToken)
        replica.ingest(changes)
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
        for _ in 0..<5 {
            let outgoing = try replica.outgoingItems()
            if outgoing.isEmpty { break }
            for (record, stamp) in outgoing {
                do {
                    let saved = try await transport.save(record)
                    report.sends.append(FamilySend(type: .item, bytes: record.payload.count))
                    replica.itemSaved(saved, stamp: stamp)
                } catch FamilyTransportError.serverRecordChanged(let server) {
                    replica.ingestItem(server)
                }
            }
        }
        return true
    }
}
