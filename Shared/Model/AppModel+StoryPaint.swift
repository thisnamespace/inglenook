import CoreGraphics
import Foundation
import InglenookCore
import Observation

// Painted pictures (`StoryPainting`). What may go, the company, and the order of the checks are in
// `InglenookCore`: this opens the pictures, shows what goes, sends it once it is agreed and keeps what passed.

/// One picture being painted. In memory only, and it goes as Inglenook locks.
@MainActor @Observable
final class StoryPaintDesk {
    /// One that goes, with the picture its very bytes open as.
    struct Picture {
        let reference: StoryPaintReference
        let shown: FoodPhotoOnDevice.Drawn
    }

    /// The exact words and pictures about to go, for the sheet that shows them.
    struct Going: Identifiable {
        let id = UUID()
        let words: String
        let keptBack: Int
        /// Apple's model couldn't finish, so Inglenook checked them itself.
        let isOurCheck: Bool
        let pictures: [Picture]
        fileprivate var answer: CheckedContinuation<Bool, Never>?
    }

    /// What is being painted, or nil.
    fileprivate(set) var subject: StoryPaintAsk.Subject?
    fileprivate(set) var going: Going?
    fileprivate(set) var problem: (subject: StoryPaintAsk.Subject, words: String)?
    @ObservationIgnored fileprivate var work: Task<Void, Never>?
    @ObservationIgnored fileprivate var turn = 0

    /// The answer on the sheet. Closing it any other way is No.
    func answer(_ send: Bool) {
        guard let going else { return }
        self.going = nil
        going.answer?.resume(returning: send)
    }

    func clear() {
        turn += 1
        work?.cancel()
        work = nil
        answer(false)
        subject = nil
        problem = nil
    }

    fileprivate func show(_ words: String, keptBack: Int, isOurCheck: Bool, pictures: [StoryPaintDesk.Picture]) async -> Bool {
        answer(false)
        return await withCheckedContinuation { going = Going(words: words, keptBack: keptBack, isOurCheck: isOurCheck, pictures: pictures, answer: $0) }
    }
}

extension AppModel {
    /// A build that has it, on a grown-up's own device.
    var offersStoryPictures: Bool { StoryPainting.isOffered && mayKeepStoryFriends }

    /// Asks for one picture, and keeps it for the grown-up to look at if it passes.
    /// - Parameter withDrawing: the child's drawing may go too, if the checks on this device find nothing in it.
    func paint(_ subject: StoryPaintAsk.Subject, withDrawing: Bool = false) {
        let desk = storyMaking.painting
        guard offersStoryPictures, desk.subject == nil else { return }
        desk.turn += 1
        let turn = desk.turn
        desk.subject = subject
        desk.problem = nil
        desk.work = Task {
            var problem: String?
            do { try await self.paintNow(subject, withDrawing: withDrawing) } catch is CancellationError {} catch {
                problem = error is NetworkGuardError ? StoryPaintProblem.off.errorDescription : self.paintProblem(error)
            }
            guard desk.turn == turn else { return }
            if let problem { desk.problem = (subject, problem) }
            desk.subject = nil
            desk.work = nil
        }
    }

    /// The grown-up's answer to a picture waiting for them. A no deletes it.
    func answerPainting(_ yes: Bool, picture: ItemPicture.ID, of subject: StoryPaintAsk.Subject) {
        var unused: ItemPicture.ID?
        guard changeStoryFriends({ unused = try $0.answerPainting(yes, picture: picture, of: subject) }) == nil else { return }
        dropStoryDrawings([unused])
    }

    func removePainting(of subject: StoryPaintAsk.Subject) {
        var unused: ItemPicture.ID?
        guard changeStoryFriends({ unused = $0.removePainting(of: subject) }) == nil else { return }
        dropStoryDrawings([unused])
    }

    /// A story's agreed pictures, opened for a PDF.
    func storyPageImages(_ pictures: [Int: ItemPicture.ID]) async -> [Int: StoryPageImage] {
        var images: [Int: StoryPageImage] = [:]
        for (page, id) in pictures {
            if let image = await storyDrawing(id, longestSide: SealedPicture.longestSide) { images[page] = StoryPageImage(image: image) }
        }
        return images
    }

    private func paintProblem(_ error: Error) -> String {
        switch error {
        case StoryRefusal.secondLook: "The picture didn't pass its second look, so it was thrown away."
        case is StoryPaintProblem, is StoryPaintHeld, is StoryRefusal, is StoryFriendProblem, is CloudShieldStop, is CostNotAgreed, is LockedMeanwhile, is PictureProblem:
            error.localizedDescription
        default: BrainRouting.reason(error, brain: paintSettings)
        }
    }

    private var paintSettings: BrainSettings { BrainSettings(kind: StoryPainting.company.kind, model: StoryPainting.company.paintModel) }

    private func paintNow(_ subject: StoryPaintAsk.Subject, withDrawing: Bool) async throws {
        let mark = openMark
        guard state == .unlocked else { throw LockedMeanwhile() }
        guard vault.storyPicturesOn else { throw vault.ownBrainKey(for: StoryPainting.company.kind) == nil ? StoryPaintProblem.noKey : .off }
        let ask = try vault.paintAsk(subject)
        let pictures = try await paintReferences(ask, subject: subject, withDrawing: withDrawing)
        let clean = try await vault.storyShield.withStandIn.clean(CloudWords(question: ask.words, theirs: ask.typed), model: shieldStep)
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        let words = ask.namingFavourites(clean.words.question)
        // The sheet names the company and what it keeps, and shows all that goes, so it stands in for the consent sheet.
        guard await storyMaking.painting.show(words, keptBack: ask.linesKeptBack, isOurCheck: clean.usedStandIn, pictures: pictures) else { throw CancellationError() }
        try await agreeCost(paintSettings, CostEstimate.painting)
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        // Something may have been changed or switched off while the sheets were up.
        guard try vault.paintAsk(subject) == ask else { throw StoryPaintProblem.changed }
        let removed = clean.removed
        let painter = StoryPainter(ask, send: { [weak self] request, purpose in
            guard let self else { throw CancellationError() }
            return try await self.sendPaint(request, purpose: purpose, removed: removed, mark: mark)
        }, check: { bytes in
            guard let whole = await FoodPhotoOnDevice.redraw(bytes), let made = await FoodPhotoOnDevice.picture(from: whole, crop: .whole) else { return nil }
            return (made.clean, await FoodPhotoOnDevice.check(made.clean))
        })
        let made = try await painter.paint(words: words, pictures: pictures.map(\.reference), apiKey: vault.ownBrainKey(for: StoryPainting.company.kind))
        try Task.checkCancellation()
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        guard let image = PictureSizing.image(from: made.bytes, longestSide: CleanPicture.longestSide) else { throw StoryPaintProblem.notChecked }
        let id = try sealStoryDrawing(image)
        var unused: ItemPicture.ID?, problem: Error?
        changeStoryFriends {
            do { unused = try $0.keepPainting(id, of: subject) } catch { problem = error }
        }
        dropStoryDrawings([problem == nil ? unused : id])
        if let problem { throw problem }
    }

    /// The agreed pictures of the friends in it, or a friend's drawing, each drawn again and checked now.
    private func paintReferences(_ ask: StoryPaintAsk, subject: StoryPaintAsk.Subject, withDrawing: Bool) async throws
        -> [StoryPaintDesk.Picture] {
        var wanted: [(id: ItemPicture.ID, what: StoryPaintReference.What, label: String)] = []
        if case .friend(let id) = subject {
            if withDrawing, let drawing = vault.storyFriends.friend(id)?.drawing { wanted = [(drawing, .drawing, "Friend A")] }
        } else {
            wanted = ask.who.compactMap { who in who.painted.map { ($0, .painted, who.label) } }
        }
        var found: [StoryPaintDesk.Picture] = []
        for one in wanted {
            guard let image = await storyDrawing(one.id, longestSide: SealedPicture.longestSide),
                  let made = await FoodPhotoOnDevice.picture(from: FoodPhotoOnDevice.Drawn(image: image), crop: .whole) else { throw StoryPaintProblem.notChecked }
            let findings = await FoodPhotoOnDevice.check(made.clean)
            guard let reference = StoryPaintReference(made.clean, findings: findings, what: one.what, label: one.label) else {
                throw StoryPaintHeld(why: StoryPaintReference.stops(made.clean, findings: findings, what: one.what) ?? "")
            }
            found.append(StoryPaintDesk.Picture(reference: reference, shown: made.shown))
        }
        return found
    }

    /// One request. The switch, the key and the lock are looked at again as it goes.
    private func sendPaint(_ request: URLRequest, purpose: String, removed: [ShieldDetail], mark: LockWatch.Mark) async throws -> Data {
        try Task.checkCancellation()
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        guard offersStoryPictures, !isUITest, vault.storyPicturesOn else { throw StoryPaintProblem.off }
        let networkGuard = vault.storyPicturesGuard
        let sent = try await logged(EgressRecord(host: StoryPainting.company.host, purpose: purpose, sources: [.storyPictures],
                                                 bytesSent: request.httpBody?.count ?? 0, removed: removed)) {
            try await counted(request, networkGuard: networkGuard, for: .storyPictures)
        }
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        return sent.data
    }
}

/// A drawing the checks on this device kept here.
private struct StoryPaintHeld: LocalizedError {
    let why: String
    var errorDescription: String? { "\(why) Nothing was sent. You can have them painted from their words instead." }
}
