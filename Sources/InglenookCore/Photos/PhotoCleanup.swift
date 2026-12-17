import Foundation

/// What Inglenook reads about one photo to decide on clean-up: metadata only, never pixels,
/// places or text found in the photo. The app fills these from PhotoKit and keeps them in memory
/// for one scan; nothing here is written to the vault (rule 6).
public struct PhotoFacts: Sendable, Hashable, Identifiable {
    public let id: String
    public let created: Date?
    public let isScreenshot: Bool
    public let isFavourite: Bool
    public let isHidden: Bool
    /// Edited in Photos, a screenshot marked up included.
    public let isEdited: Bool
    /// Shared by every photo in one burst. Nil when the photo isn't part of a burst.
    public let burstID: String?
    /// The person chose this one in Photos' burst viewer.
    public let isBurstUserPick: Bool
    /// The camera's own pick, shown as the burst's cover until the person chooses.
    public let isBurstAutoPick: Bool
    /// False when the original is only in iCloud. Those are counted and skipped, never downloaded.
    public let isOnDevice: Bool

    public init(id: String, created: Date?, isScreenshot: Bool = false, isFavourite: Bool = false,
                isHidden: Bool = false, isEdited: Bool = false, burstID: String? = nil,
                isBurstUserPick: Bool = false, isBurstAutoPick: Bool = false, isOnDevice: Bool = true) {
        self.id = id
        self.created = created
        self.isScreenshot = isScreenshot
        self.isFavourite = isFavourite
        self.isHidden = isHidden
        self.isEdited = isEdited
        self.burstID = burstID
        self.isBurstUserPick = isBurstUserPick
        self.isBurstAutoPick = isBurstAutoPick
        self.isOnDevice = isOnDevice
    }

    /// Never offered for clean-up and never deleted, whoever asks.
    var isProtected: Bool { isFavourite || isHidden }
}

/// One burst's extras: the photos that can go, and the one it keeps.
public struct BurstExtras: Sendable, Hashable, Identifiable {
    public let burstID: String
    public let kept: [PhotoFacts]
    public let extras: [PhotoFacts]
    public var id: String { burstID }
}

/// One square in a row of previews. Only the id and a mark, so the app knows what to draw; the
/// preview itself is read on the device when the square comes on screen, and is never kept.
public struct PhotoTile: Sendable, Hashable, Identifiable {
    public let id: String
    /// When it was taken, for the words beside a larger look at it.
    public let created: Date?
    /// False for a hidden photo. Its square shows an icon and the photo is never read: it is hidden
    /// in Photos, so Inglenook doesn't put it on screen.
    public let showsPreview: Bool

    public init(id: String, created: Date? = nil, showsPreview: Bool = true) {
        self.id = id
        self.created = created
        self.showsPreview = showsPreview
    }
}

/// What a scan found. Held in memory while the Clean up screen is open.
public struct PhotoCleanupFindings: Sendable, Hashable {
    public var oldScreenshots: [PhotoFacts] = []
    public var bursts: [BurstExtras] = []
    /// Photos that would have been offered but are only in iCloud.
    public var skippedInICloud = 0

    public init(oldScreenshots: [PhotoFacts] = [], bursts: [BurstExtras] = [], skippedInICloud: Int = 0) {
        self.oldScreenshots = oldScreenshots
        self.bursts = bursts
        self.skippedInICloud = skippedInICloud
    }

    public var burstExtras: [PhotoFacts] { bursts.flatMap(\.extras) }
    public var isEmpty: Bool { oldScreenshots.isEmpty && bursts.isEmpty }

    /// The same findings once the person has looked at these photos and chosen to keep them. A kept
    /// screenshot leaves the list. A kept extra joins the photos its burst keeps, and a burst with
    /// no extras left is dropped. Nothing here can make a photo that was kept into one that can go.
    public func keeping(_ ids: Set<String>) -> PhotoCleanupFindings {
        guard !ids.isEmpty else { return self }
        var result = self
        result.oldScreenshots.removeAll { ids.contains($0.id) }
        result.bursts = bursts.compactMap { burst in
            let staying = burst.extras.filter { ids.contains($0.id) }
            guard !staying.isEmpty else { return burst }
            let extras = burst.extras.filter { !ids.contains($0.id) }
            return extras.isEmpty ? nil : BurstExtras(burstID: burst.burstID, kept: burst.kept + staying, extras: extras)
        }
        return result
    }
}

/// Which photos the Clean up screen offers, and which a delete may touch. Plain values, so the
/// rules are tested without PhotoKit and the core still builds on Linux.
///
/// - Screenshots older than 30 days.
/// - Burst extras: every photo in a burst except the one kept.
/// - Never a whole burst, never a favourite, never a hidden photo, never an edited one.
/// - The burst keeps the photo the person picked; else its favourites, hidden or edited photos;
///   else the camera's pick; else the first one taken.
public enum PhotoCleanupRules {
    public static let screenshotAgeDays = 30

    public static func findings(in photos: [PhotoFacts], now: Date, calendar: Calendar = .current) -> PhotoCleanupFindings {
        var result = PhotoCleanupFindings()

        let groups = Dictionary(grouping: photos.filter { $0.burstID != nil }, by: { $0.burstID! })
        for burstID in groups.keys.sorted() {
            let members = unique(groups[burstID] ?? [])
            let kept = keepers(of: members)
            let keptIDs = Set(kept.map(\.id))
            let extras = members.filter { !keptIDs.contains($0.id) }
            let local = extras.filter(\.isOnDevice)
            result.skippedInICloud += extras.count - local.count
            if !local.isEmpty {
                result.bursts.append(BurstExtras(burstID: burstID, kept: kept, extras: sorted(local)))
            }
        }

        let cutoff = calendar.date(byAdding: .day, value: -screenshotAgeDays, to: now) ?? now
        let screenshots = unique(photos).filter {
            $0.isScreenshot && $0.burstID == nil && !$0.isProtected && !$0.isEdited
                && ($0.created.map { $0 < cutoff } ?? false)
        }
        result.oldScreenshots = sorted(screenshots.filter(\.isOnDevice))
        result.skippedInICloud += screenshots.count - result.oldScreenshots.count
        return result
    }

    /// The photos a burst keeps. Never empty for a burst with any photos in it.
    public static func keepers(of burst: [PhotoFacts]) -> [PhotoFacts] {
        let members = sorted(unique(burst))
        let chosen = members.filter { $0.isBurstUserPick || $0.isProtected || $0.isEdited }
        if !chosen.isEmpty { return chosen }
        if let auto = members.first(where: \.isBurstAutoPick) { return [auto] }
        return members.first.map { [$0] } ?? []
    }

    /// Checks a delete, from the Clean up screen or a brain's `photos.delete`, against the rules.
    /// - Parameters:
    ///   - requested: the photo ids asked for.
    ///   - library: those photos as they are now, and every other photo in their bursts.
    /// - Returns: the ids that may go, in the order asked, and how many were held back.
    public static func checkDelete(_ requested: [String], library: [PhotoFacts]) -> (allowed: [String], heldBack: Int) {
        let byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var asked: [String] = []
        for id in requested where !asked.contains(id) { asked.append(id) }
        var allowed = asked.filter { byID[$0].map { !$0.isProtected } ?? false }

        // A burst never goes whole: if every photo in it was asked for, its keepers stay.
        let bursts = Dictionary(grouping: library.filter { $0.burstID != nil }, by: { $0.burstID! })
        for members in bursts.values {
            let ids = Set(members.map(\.id))
            if ids.isSubset(of: Set(allowed)) {
                let kept = Set(keepers(of: members).map(\.id))
                allowed.removeAll { kept.contains($0) }
            }
        }
        return (allowed, asked.count - allowed.count)
    }

    /// The squares a Clean up row shows for these photos, in the order given and each once.
    /// A hidden photo, which a burst always keeps, has its place in the row, so the counts beside
    /// it still add up, but shows no preview.
    public static func tiles(_ photos: [PhotoFacts]) -> [PhotoTile] {
        unique(photos).map { PhotoTile(id: $0.id, created: $0.created, showsPreview: !$0.isHidden) }
    }

    /// The squares on the card for a delete a brain proposed: one for each id, in the order asked
    /// and each once. Nothing is known about these photos yet, so the app's photo source decides
    /// whether each may be shown, and never shows a hidden one.
    public static func tiles(ids: [String]) -> [PhotoTile] {
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }.map { PhotoTile(id: $0) }
    }

    /// The button and the result, worded as what happens: never a claim about space freed.
    public static func moveLabel(_ count: Int) -> String {
        "Move \(count) \(count == 1 ? "photo" : "photos") to Recently Deleted"
    }

    public static func movedMessage(_ count: Int) -> String {
        "Moved \(count) \(count == 1 ? "photo" : "photos") to Recently Deleted. You can get them back from there in Photos."
    }

    private static func unique(_ photos: [PhotoFacts]) -> [PhotoFacts] {
        var seen = Set<String>()
        return photos.filter { seen.insert($0.id).inserted }
    }

    private static func sorted(_ photos: [PhotoFacts]) -> [PhotoFacts] {
        photos.sorted { ($0.created ?? .distantPast, $0.id) < ($1.created ?? .distantPast, $1.id) }
    }
}

/// Choosing photos of a burst or a set of near-duplicates to move, as in Photos' Select mode: a
/// tick on a photo means it goes. Plain code, so the app can't break the rules: a favourite or
/// hidden photo can't be ticked, and at least one photo of every set stays unticked.
public enum PhotoSetChoice {
    /// Whether the person may tick this photo. Never a favourite or a hidden photo.
    public static func canGo(_ photo: PhotoFacts) -> Bool {
        !photo.isFavourite && !photo.isHidden
    }

    /// `chosen` after tapping one photo of `set`. Ticking does nothing for a photo that can't go,
    /// or for the last unticked photo of the set.
    public static func toggled(_ photo: PhotoFacts, in chosen: Set<String>, set: [PhotoFacts]) -> Set<String> {
        var chosen = chosen
        if chosen.contains(photo.id) {
            chosen.remove(photo.id)
        } else {
            let staying = set.filter { !chosen.contains($0.id) }
            guard canGo(photo), staying.count > 1 else { return chosen }
            chosen.insert(photo.id)
        }
        return chosen
    }

    /// Whether ticking this photo is allowed now.
    public static func canTick(_ photo: PhotoFacts, in chosen: Set<String>, set: [PhotoFacts]) -> Bool {
        chosen.contains(photo.id) || toggled(photo, in: chosen, set: set) != chosen
    }

    /// "2 of 5 selected".
    public static func selectedLabel(_ chosen: Set<String>, of photos: [PhotoFacts]) -> String {
        "\(chosen.intersection(photos.map(\.id)).count) of \(photos.count) selected"
    }
}
