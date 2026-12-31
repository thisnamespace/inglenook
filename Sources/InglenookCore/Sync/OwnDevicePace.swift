import Foundation

// How soon this person's own devices hear from each other while Inglenook is open and unlocked.
// A change goes a few seconds after the last one, and a small look at the zone finds what the others
// sent. Nothing here runs while Inglenook is locked (rule 10): the app stops asking.

/// What a look at the zone found.
public enum OwnDeviceLook: Equatable, Sendable {
    case news
    case quiet
    case unreachable
}

/// When to look next. Often at first, less often when nothing has come for a while, as on an iPad
/// left open in the kitchen, and less often still when iCloud can't be reached.
public struct OwnDevicePace: Equatable, Sendable {
    /// While a device waits to join or to be approved, someone is holding both and watching.
    static let joining: TimeInterval = 5
    static let open: TimeInterval = 20
    static let settled: TimeInterval = 60
    static let longest: TimeInterval = 300
    /// About five minutes of looks that found nothing.
    static let looksUntilSettled = 15

    private var quietLooks = 0
    private var misses = 0

    public init() {}

    public mutating func looked(_ found: OwnDeviceLook) {
        switch found {
        case .news: (quietLooks, misses) = (0, 0)
        case .quiet: (quietLooks, misses) = (quietLooks + 1, 0)
        case .unreachable: misses += 1
        }
    }

    public func untilNextLook(joining: Bool) -> TimeInterval {
        if misses > 0 { return min(Self.open * pow(2, Double(min(misses, 10))), Self.longest) }
        if joining { return Self.joining }
        return quietLooks >= Self.looksUntilSettled ? Self.settled : Self.open
    }

    /// How long to wait after a change before sending: 3 seconds with no other change, so a run of
    /// ticks goes as one sync, and never more than 15 from the first.
    public static func untilSend(firstChange: Date, now: Date) -> TimeInterval {
        max(0, min(3, 15 - now.timeIntervalSince(firstChange)))
    }
}

extension OwnDeviceSync {
    /// Asks the zone only whether anything changed since this device last synced. It sends nothing of
    /// the family's, changes nothing, and leaves taking it in to `run`. A zone that is gone counts as
    /// news, so the sync that follows says so.
    public static func look(_ state: OwnDeviceState, over transport: some SealedZoneTransport) async -> OwnDeviceLook {
        if case .stopped = state.phase { return .quiet }
        do {
            let changes = try await transport.fetchChanges(since: state.changeToken)
            return changes.records.isEmpty && changes.deletions.isEmpty ? .quiet : .news
        } catch SealedTransportError.familyEnded {
            return .news
        } catch {
            return .unreachable
        }
    }
}

extension Vault {
    /// Whether anything that travels was changed here and hasn't been sent. What belongs to this
    /// device alone, such as a line in the Sent log, doesn't count.
    public var hasChangesToSync: Bool {
        guard let ready = readyToSync() else { return false }
        var state = ready.state
        state.noteLocal(ready.local)
        state.noteSetup(setupValues())
        return state.waitingToSend > 0
    }
}

extension OwnDeviceState {
    /// Someone is pairing a device: this one waits for approval, or another waits for this one's.
    public var isPairing: Bool { phase == .joining || !pendingJoins.isEmpty }

    public var isStopped: Bool {
        if case .stopped = phase { return true }
        return false
    }
}
