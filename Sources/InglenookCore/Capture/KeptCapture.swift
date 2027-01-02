import Foundation

// Capture's drafts kept across a lock (Michael's decision, 26 Dec 2026, under rule 6). As Inglenook
// locks with the Capture sheet open, the events and reminders it found and you haven't added or
// skipped go into the vault with the rest of the kept place (`KeptPlace`), as the event and reminder
// forms do. After Face ID the sheet opens again with them, and they are deleted from the vault; one
// over a day old is deleted unread. Only the drafts are kept: never the picture, never the text they
// were read from beyond each draft's own line, and never a draft from a line read only because you
// tapped Read it anyway (`SecurityCodes`).

/// The Capture sheet's drafts, kept while Inglenook is locked.
public struct KeptCapture: Codable, Sendable, Equatable {
    /// The drafts still waiting for Add or Skip, in the order shown.
    public var drafts: [CaptureDraft]
    /// The draft whose form was open over the sheet, so saving it there takes it off the list.
    public var formDraftID: String?
    /// What emails had in them and nobody has added or skipped. Never the email or who sent it. Nil on one kept by an older version.
    public var things: [EmailThing]?

    /// The drafts taken out of Add all, by their ids. Nil on one kept by an older version, and when none were.
    public var unticked: [String]?

    public init(drafts: [CaptureDraft], formDraftID: String? = nil, things: [EmailThing]? = nil) {
        self.things = things
        self.drafts = drafts
        self.formDraftID = formDraftID
    }

    /// What to keep of the drafts on the sheet as Inglenook locks, or nil when nothing is worth it.
    /// A draft from a line with a security code is dropped, as a read-anyway line is never kept.
    /// - Parameter withAmounts: false with the money lock on, whose amounts are only ever in its own file.
    public static func keeping(_ drafts: [CaptureDraft], things: [EmailThing] = [], withAmounts: Bool = true, formDraftID: String? = nil) -> KeptCapture? {
        let things = things.compactMap { $0.kept(withAmounts: withAmounts) }
        let kept = drafts.filter { !SecurityCodes.isSecurityLine($0.line) && !SecurityCodes.isSecurityLine($0.title) }
        guard !kept.isEmpty || !things.isEmpty else { return nil }
        let form = formDraftID.flatMap { id in kept.contains { $0.id == id } || things.contains { $0.id.uuidString == id } ? id : nil }
        // Who sent an email isn't kept, only the draft's own line.
        let drafts = kept.prefix(CaptureReader.maxDrafts).map { draft in
            var draft = draft
            draft.sentBy = nil
            return draft
        }
        return KeptCapture(drafts: drafts, formDraftID: form, things: things.isEmpty ? nil : things)
    }

    /// What Settings, Privacy, What Inglenook knows says about it.
    public var listing: String {
        let titles = drafts.map(\.title) + (things ?? []).map(\.title), count = titles.count
        let found = "Capture, \(count) \(count == 1 ? "thing" : "things") found and not added yet"
        guard let first = titles.first else { return found }
        let more = count > 1 ? " and \(count - 1) more" : ""
        return "\(found): \(KeptText.quoted(first))\(more)"
    }
}
