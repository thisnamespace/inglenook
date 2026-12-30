import Foundation

/// The gentle sounds a check-in can ask with in place of the phone's own. They come with the app, made by
/// `scripts/make-chimes.py`, and hold no words, so they say the same at every briefing level.
public enum CheckInChime: String, Sendable, CaseIterable, Hashable, Identifiable {
    case twoNotes = "chime-two-notes"
    case rising = "chime-rising"
    case bowl = "chime-bowl"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .twoNotes: "Two notes"
        case .rising: "Three rising notes"
        case .bowl: "Soft bowl"
        }
    }

    /// The file's name in the app, as a notification asks for it.
    public var file: String { rawValue + ".caf" }
}

extension CheckIn {
    /// Nil for the phone's own sound, and for one this version doesn't have.
    public var chime: CheckInChime? {
        get { chimeName.flatMap(CheckInChime.init(rawValue:)) }
        set { chimeName = newValue?.rawValue }
    }
}
