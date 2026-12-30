import Foundation

// The family's shared photos, for anything in the app that shows a few of them, such as a journey through a year (30 Dec
// 2026). This is all another feature needs to know: it asks here, and never the home. What stands behind it is the home's
// photo abilities (`HomePhotoAbility`), once an adult has said yes to them.
//
// The rules that go with a photo, whoever shows it:
// - only from albums both adults share, and never a screenshot, a document, or a hidden or locked photo;
// - a picture is live. Hold it in memory while it is on screen, let go of it when the screen closes or Inglenook locks, and
//   never write it down, small or large. What may be kept is a photo's id, and words the family wrote or tapped to keep;
// - no brain off this device is told of one: not the picture, a name, a place, a day or a word about it, at any setting;
// - somebody the family asked not to be shown is already left out, unless they were searched for by name.

/// One shared photo, without its picture.
public struct SharedPhoto: Sendable, Hashable, Identifiable {
    /// The home's own, which stays the same.
    public var id: String
    /// The day it was taken, as "2026-08-14".
    public var day: String?
    /// What the family has said about it.
    public var words: String?
    public var place: String?
    /// Who the home knows is in it, by the names it has for them.
    public var people: [String]

    public init(id: String, day: String? = nil, words: String? = nil, place: String? = nil, people: [String] = []) {
        self.id = id
        self.day = day
        self.words = words
        self.place = place
        self.people = people
    }
}

/// Which photos to look for. Everything left out is any.
public struct SharedPhotoAsk: Sendable, Hashable {
    /// The most one ask gives.
    public static let most = 40

    /// The first and last day, both included, as "2026-08-14".
    public var from: String?
    public var until: String?
    /// Who or what is in it, in a few words: "Ella", "the beach".
    public var words: String?
    public var place: String?

    public init(from: String? = nil, until: String? = nil, words: String? = nil, place: String? = nil) {
        self.from = from
        self.until = until
        self.words = words
        self.place = place
    }
}

public enum SharedPhotoProblem: Error, Sendable, Equatable {
    /// Photos from the home aren't switched on, or this isn't an adult's phone.
    case off
    /// Why the home couldn't be asked or didn't answer, in words to show.
    case couldNot(String)

    public var message: String {
        switch self {
        case .off: "Photos from your home are off on this phone. Switch them on in Settings, Home Assistant, From your home."
        case .couldNot(let words): words
        }
    }
}

/// Where the family's shared photos come from. The app has one, or none while they are off: `AppModel.sharedPhotos`.
/// Every ask is one message to the home and one line in the Sent log, so ask when somebody looks and not before.
@MainActor
public protocol SharedPhotoSource {
    /// Those that match, oldest first, up to `SharedPhotoAsk.most`, with no pictures.
    func photos(_ ask: SharedPhotoAsk) async throws -> [SharedPhoto]
    /// One picture, a JPEG or a PNG, to draw and not to keep. `large` is for filling a screen.
    func picture(of id: SharedPhoto.ID, large: Bool) async throws -> Data
}
