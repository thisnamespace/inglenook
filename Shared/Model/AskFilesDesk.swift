import Foundation
import InglenookCore
import Observation

/// The pictures and the file waiting by the box, and the answer on its way. In memory only: there is no file of them and
/// nothing of them in the vault, and they go at a lock, on a new conversation or with Remove.
@MainActor
@Observable
final class AskFilesDesk {
    struct File: Identifiable {
        var attachment: AskAttachment
        /// The picture drawn again, larger than what may go, to crop from. Nil for a file's words and a scan.
        var whole: FoodPhotoOnDevice.Drawn?
        /// What would go, opened from those very bytes, to show small.
        var shown: FoodPhotoOnDevice.Drawn?
        /// What it was called, for the screen only. Never sent or kept.
        var name: String
        /// The part kept, to look at afresh when a face is uncovered.
        var crop = CropBox.whole
        /// An adult tapped to leave a face showing, for this picture only.
        var showsFaces = false
        /// Sent at least once, so it goes only with a follow-up.
        var isSent = false
        var id: UUID { attachment.id }
    }

    /// A question waiting for a yes, with what would go.
    struct Waiting {
        let check: EverydaySendCheck
        let question: String
        let turn: UUID
        let files: [UUID]
        let handedOver: Bool
        let asked: Date
        /// Something was said over the question, so only the card's tap will do now.
        var isCutShort = false
    }

    var files: [File] = []
    /// Why something couldn't be added, or what to know about it.
    var note: String?
    /// Being read and checked.
    var busy = 0
    var waiting: Waiting?
    /// What this conversation has had a yes to.
    @ObservationIgnored var approval = EverydayApproval()
    /// A question with files held at a spending limit, so that carrying on sends them with it.
    @ObservationIgnored var held: (question: String, files: [UUID])?
    /// The answer on its way, for Stop.
    @ObservationIgnored var task: Task<Void, Never>?
    /// Goes up with each `clear`, so work that was waiting can tell it is no longer wanted.
    @ObservationIgnored private(set) var turn = 0

    var attachments: [AskAttachment] { files.map(\.attachment) }

    /// Whether this device is a child's, asked each time so that a profile changed since counts. Set as something is added,
    /// and a child's until then.
    @ObservationIgnored var isAChilds: @MainActor () -> Bool = { true }

    /// Something hasn't been checked or can't go as it is.
    var isStopped: Bool { stopWords != nil }

    /// Why they can't go as they are, or nil when they can.
    var stopWords: String? {
        guard busy == 0 else { return AskAttachments.stillChecking }
        let isChild = isAChilds()
        return files.lazy.compactMap { PictureRule.stopWords($0.attachment, isChild: isChild) }.first
    }

    var hasUnsent: Bool { files.contains { !$0.isSent } }

    /// The attachments with these ids, or nil when one of them has gone.
    func attachments(_ ids: [UUID]) -> [AskAttachment]? {
        let found = attachments.filter { ids.contains($0.id) }
        return found.count == ids.count ? found : nil
    }

    func remove(_ id: UUID) {
        files.removeAll { $0.id == id }
        note = nil
        waiting = nil
    }

    func clear() {
        turn += 1
        files = []
        note = nil
        busy = 0
        waiting = nil
        approval = EverydayApproval()
        held = nil
    }
}

/// A sheet of a picture's own, over whatever is in front (`AskPictureSheets`).
enum AskPictureSheet: Identifiable, Equatable {
    /// An adult, told what was found, by the turn that waits.
    case asks(UUID)
    /// A child's picture that can't go, by the picture.
    case stopped(UUID)

    var id: UUID {
        switch self {
        case .asks(let id), .stopped(let id): id
        }
    }
}
