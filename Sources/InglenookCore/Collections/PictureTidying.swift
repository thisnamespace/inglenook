import Foundation

/// When a picture's file may go. A file no item points at waits a week first, so a picture replaced or
/// deleted just before Inglenook was closed, or before a save that failed, is never lost with it (Fable's
/// review, 28 Dec 2026). Run only as Inglenook opens, when the vault is what is on the disk.
public enum PictureTidying {
    public static let waits = MissingFor.week

    /// - Parameters:
    ///   - files: every picture file there is.
    ///   - kept: the pictures an item has.
    ///   - since: when each unused one was first seen to be.
    /// - Returns: the files to delete now, and the dates to keep for the rest.
    public static func step(files: Set<UUID>, kept: Set<UUID>, since: [UUID: Date], now: Date = Date())
        -> (delete: Set<UUID>, since: [UUID: Date]) {
        let step = MissingFor.step(missing: files.subtracting(kept), since: since, waits: waits, now: now)
        return (step.gone, step.since)
    }
}
