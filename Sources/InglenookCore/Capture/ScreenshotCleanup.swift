import Foundation

// Offering to delete a shared screenshot once it has been dealt with (Michael's decision of
// 26 Dec 2026). After every draft found in a picture has been added or skipped, Inglenook offers to
// move the original to Recently Deleted in Photos:
// - only with Photos on at Read and write;
// - only when it is certainly the same picture: Photos' own id from the photo picker, or a file in
//   Photos whose bytes are exactly the shared picture's (`CapturePicture`), and no other file like it;
// - never for a picture that wasn't read, or that found nothing, or with a draft still waiting;
// - only when everything found in it was shown (Michael, 26 Dec 2026): never when a line was left
//   out as a security code, the text was cut, the drafts reached their limit, Apple's model couldn't
//   finish reading it, or a draft found in it never reached the sheet;
// - several at once in one offer, and always with the user's tap (rule 4: a delete waits for a tap).

/// Where some of a capture's drafts came from: one shared item, or one picked photo.
public struct CaptureOrigin: Identifiable, Hashable, Sendable {
    public var id: UUID
    /// Fingerprints of the pictures the share extension read.
    public var pictures: [CapturePicture]
    /// Photos' own ids, for pictures chosen with the photo picker.
    public var assetIDs: [String]
    /// The id of every draft found in it.
    public var draftIDs: Set<String>
    /// False when something in it may not have been shown: a line left out as a security code, text
    /// cut at `CaptureReader.maxCharacters`, drafts cut at `CaptureReader.maxDrafts`, or Apple's
    /// model failing part-way.
    public var complete: Bool

    public init(id: UUID = UUID(), pictures: [CapturePicture] = [], assetIDs: [String] = [], draftIDs: Set<String>,
                complete: Bool = true) {
        self.id = id
        self.pictures = pictures
        self.assetIDs = assetIDs
        self.draftIDs = draftIDs
        self.complete = complete
    }

    public var hasPictures: Bool { !pictures.isEmpty || !assetIDs.isEmpty }
}

public enum ScreenshotCleanup {
    /// The origins whose pictures may be offered now: Photos is at Read and write, they were read in
    /// full and found something, everything found was shown, and none of their drafts is still
    /// waiting for Add or Skip.
    /// - Parameters:
    ///   - waiting: the ids of drafts still on the sheet.
    ///   - shown: the ids of every draft that has been on the sheet.
    public static func ready(_ origins: [CaptureOrigin], waiting: Set<String>, shown: Set<String>,
                             policy: AccessPolicy) -> [CaptureOrigin] {
        guard policy.allows(.write, on: .photos) else { return [] }
        return origins.filter {
            $0.hasPictures && $0.complete && !$0.draftIDs.isEmpty && $0.draftIDs.isSubset(of: shown)
                && $0.draftIDs.isDisjoint(with: waiting)
        }
    }

    /// True when reading `text` could have shown everything in it: the text wasn't cut, the drafts
    /// didn't reach their limit, and no line was left out as a security code.
    /// - Parameters:
    ///   - found: how many drafts plain code found in it.
    ///   - readCodes: Read it anyway was tapped, so no line was left out.
    public static func readInFull(_ text: String, found: Int, readCodes: Bool = false) -> Bool {
        text.count <= CaptureReader.maxCharacters && found < CaptureReader.maxDrafts
            && (readCodes || SecurityCodes.screen(text).leftOut == 0)
    }

    /// The Photos ids certainly the same as the shared pictures. A picture matches only when exactly
    /// one candidate has its bytes; two identical files, or none, and it isn't offered.
    /// - Parameter candidates: recent pictures in Photos, by id, with the bytes of their original file.
    public static func certain(_ pictures: [CapturePicture], candidates: [(id: String, data: Data)]) -> [String] {
        var ids: [String] = []
        for picture in pictures {
            let found = candidates.filter { picture.matches($0.data) }
            if found.count == 1, let id = found.first?.id, !ids.contains(id) { ids.append(id) }
        }
        return ids
    }

    /// Every picture the offer may name: picker ids as they are, and the certain matches.
    public static func offerable(_ origins: [CaptureOrigin], matched: [String]) -> [String] {
        var ids: [String] = []
        for id in origins.flatMap(\.assetIDs) + matched where !ids.contains(id) { ids.append(id) }
        return ids
    }

    /// "Delete the 3 pictures you shared from Photos?"
    public static func question(_ count: Int) -> String {
        count == 1 ? "Delete the picture you shared from Photos?" : "Delete the \(count) pictures you shared from Photos?"
    }

    public static func detail(_ count: Int) -> String {
        let them = count == 1 ? "it" : "them"
        return "You've added or skipped everything Inglenook found in \(them). \(count == 1 ? "It moves" : "They move") to Recently Deleted, where you can get \(them) back for 30 days."
    }

    public static func confirmTitle(_ count: Int) -> String {
        count == 1 ? "Delete picture" : "Delete \(count) pictures"
    }

    public static let keepTitle = "Keep"
}
