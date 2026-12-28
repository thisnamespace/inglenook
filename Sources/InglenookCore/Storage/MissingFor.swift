import Foundation

/// When something that can't be found may be taken as gone: once it has been missing for a week, not the
/// first time it isn't there. What looks gone may only be late, or unread for a day.
public enum MissingFor {
    public static let week: TimeInterval = 7 * 24 * 60 * 60

    /// - Parameters:
    ///   - missing: what isn't there now.
    ///   - since: when each was first seen to be missing.
    /// - Returns: what may go now, and the dates to keep for the rest.
    public static func step<ID: Hashable>(missing: Set<ID>, since: [ID: Date], waits: TimeInterval = week,
                                          now: Date = Date()) -> (gone: Set<ID>, since: [ID: Date]) {
        var gone: Set<ID> = [], waiting: [ID: Date] = [:]
        for id in missing {
            // A clock put back starts the week again rather than ending it.
            let first = min(since[id] ?? now, now)
            if now.timeIntervalSince(first) >= waits { gone.insert(id) } else { waiting[id] = first }
        }
        return (gone, waiting)
    }
}
