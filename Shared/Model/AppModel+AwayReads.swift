import Foundation
import InglenookCore

// Letters, bank statements and cookery book pages, read on this device so that the reading goes on when the person leaves
// (Michael's decision, 30 Dec 2026). The files and photos are in memory until each has been read and are never kept. What
// was read while Inglenook was locked is sealed piece by piece (`AppModel.keepGoing`, `AwaySeal`).

/// A bank statement's file, read off the disk while Inglenook was open.
struct StatementFile: Sendable {
    let name: String
    let data: Data
    let isPDF: Bool
}

/// What came of some statements.
struct ReadStatements: Sendable {
    var statements: [Statement] = []
    /// Why each of the others couldn't be read.
    var unread: [String] = []
}

extension AppModel {
    // MARK: Bank statements

    /// Reads them, one after another. Nil when nobody was waiting by the end, and then they are on Home. With the money lock
    /// on they go there sealed to its own key, so they wait for money to be opened.
    func readStatements(_ files: [StatementFile], for screen: AwayWatch) async -> ReadStatements? {
        let isBehindLock = moneyLockIsOn, key = isBehindLock ? moneySealingKey() : nil, mark = openMark
        let job = AwayResult(kind: .statement, name: files.count == 1 ? "A bank statement" : "\(files.count) bank statements", again: .screen)
        func finding(_ statements: [Statement]) -> AwayFinding? {
            guard !statements.isEmpty else { return nil }
            guard isBehindLock else { return .statements(statements) }
            return key.flatMap { try? MoneyLock.sealing(statements, to: $0) }.map { AwayFinding.behindMoneyLock([$0], count: statements.count) }
        }
        let read = try? await keepGoing(job, steps: files.count, for: screen, { [weak self] step -> ReadStatements in
            var read = ReadStatements()
            for (index, file) in files.enumerated() {
                guard let self, !Task.isCancelled else { break }
                do {
                    let statement = try await StatementView.statement(from: file.data, isPDF: file.isPDF)
                    read.statements.append(statement)
                } catch {
                    // One that can't be read doesn't stop the others.
                    read.unread.append("\(file.name): \(error.localizedDescription)")
                }
                // Locked since: all that has been read is sealed now, and none of it is held until the last file.
                if !self.stillOpen(mark), !read.statements.isEmpty {
                    self.fileAway(job.ended(finding(read.statements), total: files.count, found: read.statements.count, stop: .closed))
                    read.statements = []
                }
                step(index + 1)
            }
            return read
        }, found: { read in
            job.ended(finding(read.statements), total: files.count, found: read.statements.count)
        })
        return read
    }

    /// The money lock's public key, made now if there is none and money is open.
    private func moneySealingKey() -> Data? {
        if let key = vault.moneyLock?.paymentsKey { return key }
        guard moneyOpen != nil, let key = try? changeOpenMoney({ $0.makePaymentsKey() }) else { return nil }
        update { $0.moneyLock?.paymentsKey = key }
        return key
    }

    // MARK: A letter or a picture

    /// The words in a picture or a PDF, for Capture. Nil when nobody was waiting by the end: what there is to add from it is
    /// then on Home, and the words themselves have gone.
    func readLetter(_ file: Data, isPDF: Bool = false, for screen: AwayWatch) async throws -> String? {
        let people = vault.people, readsHere = captureReadsOnDevice, mark = openMark
        let job = letterJob()
        let found = try await keepGoing(job, for: screen, { [weak self] _ -> LetterRead in
            let words = isPDF ? try await CapturePDFText.text(in: file) : try await CaptureImageText.text(in: file)
            guard let self, !(self.stillOpen(mark) && screen.isHere) else { return LetterRead(words: words) }
            return LetterRead(words: words, drafts: await self.drafts(inLetter: words, people: people, onDevice: readsHere))
        }, found: { read in Self.ended(job, read.drafts) })
        return found?.words
    }

    /// Apple's model on a letter plain code has read already. Nil when what it found is on Home.
    func readLetterOnDevice(_ words: String, for screen: AwayWatch) async throws -> [CaptureDraft]? {
        let people = vault.people, job = letterJob()
        return try await keepGoing(job, for: screen, { [weak self] _ -> [CaptureDraft] in
            guard let self else { throw LockedMeanwhile() }
            return try await self.captureDraftsOnDevice(from: words, readCodes: true, people: people)
        }, found: { Self.ended(job, $0) })
    }

    /// The brain the person tapped Ask for, with exactly what they were shown. Nil when what it found is on Home.
    func readLetterInCloud(_ words: String, shown: CaptureBrain.Share, brain: BrainSettings, for screen: AwayWatch) async throws -> [CaptureDraft]? {
        let job = letterJob()
        return try await keepGoing(job, for: screen, { [weak self] _ -> [CaptureDraft] in
            guard let self else { throw LockedMeanwhile() }
            return try await self.askCloud(aboutCapture: words, shown: shown, brain: brain, goesOn: job.id)
        }, found: { Self.ended(job, $0) })
    }

    private struct LetterRead: Sendable {
        var words: String
        var drafts: [CaptureDraft] = []
    }

    private func letterJob() -> AwayResult { AwayResult(kind: .letter, name: "Something you gave Capture", sources: [.capture], again: .screen) }

    /// Kept as a lock keeps Capture's drafts: a line with a security code is dropped.
    private static func ended(_ job: AwayResult, _ drafts: [CaptureDraft]) -> AwayResult {
        let kept = KeptCapture.keeping(drafts)
        return job.ended(kept.map { AwayFinding.letter($0) }, total: kept?.drafts.count ?? 0, found: kept?.drafts.count ?? 0)
    }

    /// What there is to add in a letter, by plain code and then Apple's model, when no screen is there to show it as it comes.
    private func drafts(inLetter words: String, people: [String], onDevice: Bool) async -> [CaptureDraft] {
        let screened = SecurityCodes.screen(words)
        guard !screened.isEmpty else { return [] }
        var drafts = CaptureReader.readAll(screened.text, people: people, now: Date(), calendar: .current, detect: CaptureDetector.dates, readCodes: true)
        guard onDevice, let more = try? await captureDraftsOnDevice(from: screened.text, readCodes: true, people: people) else { return drafts }
        var known = Set(drafts.map(\.id))
        drafts += more.filter { known.insert($0.id).inserted }
        return drafts
    }

    /// As Inglenook locks with Capture still reading: the drafts on its sheet go with what is still to come, as one letter,
    /// and the sheet isn't opened again over it. With a form open over it, the sheet comes back as it always has.
    func leaveLetterToAway(_ place: inout KeptPlace) {
        guard place.form == nil, let capture = place.capture,
              let row = awayWork.row(for: .letter, with: .letter(capture), found: capture.drafts.count + (capture.things?.count ?? 0)) else { return }
        update { $0.away.put(row) }
        place.capture = nil
    }

    // MARK: Cookery book pages

    /// Reads some photos of pages, one after another, into the sheet, or onto Home if Inglenook locks first.
    func readRecipePages(_ photos: [Data]) {
        guard state == .unlocked, let (turn, taking) = recipePages.begin(photos) else { return }
        let session = recipePages, book = session.book, mark = openMark
        let job = AwayResult(kind: .recipes, name: book.isEmpty ? "A cookery book" : book, again: .screen)
        Task {
            // Its sheet takes each page as it is read, until a lock.
            _ = try? await keepGoing(job, steps: taking.count, for: AwayWatch(), { [weak self] step -> Int in
                var count = 0
                for (index, photo) in taking.enumerated() {
                    session.isReading(index + 1, of: taking.count, in: turn)
                    let lines = await RecipePageText.lines(in: photo)
                    guard let self, !Task.isCancelled else { break }
                    if session.isOn(turn) {
                        session.take(lines, beside: self.meals)
                    } else if !self.stillOpen(mark) {
                        self.fileAway(job.ended(.recipes([lines], book: book), total: taking.count, found: 1, stop: .closed))
                    } else {
                        // Done was tapped: it isn't wanted.
                        break
                    }
                    count += 1
                    step(count)
                }
                return count
            }, found: { _ in job.ended(nil, total: taking.count) })
            session.endReading(in: turn)
        }
    }

    /// As Inglenook locks: the recipes read and not saved yet, for Home. Those still being read join them there.
    func packRecipePages(into away: inout KeptAway) {
        let left = recipePages.pages.left, book = recipePages.book
        // Pages nobody could read are nothing to come back for.
        guard !left.isEmpty, !recipePages.recipes.isEmpty || recipePages.reading != nil else { return }
        let finding = AwayFinding.recipes(left, book: book)
        if let id = recipePages.awayID {
            away.leave(id, finding, found: left.count)
        } else if let row = awayWork.row(for: .recipes, with: finding, found: left.count) {
            away.put(row)
        } else {
            away.put(AwayResult(kind: .recipes, name: book.isEmpty ? "A cookery book" : book, total: left.count, found: left.count, finding: finding))
        }
    }

    /// Its sheet, opened from Home, has closed: what is left stays there, and with nothing left it is dealt with.
    func closeAwayRecipes(_ id: AwayResult.ID) {
        let left = recipePages.recipes.isEmpty ? [] : recipePages.pages.left
        if state == .unlocked {
            if left.isEmpty { putAwayResult(id) } else { update { $0.away.leave(id, .recipes(left, book: recipePages.book), found: left.count) } }
        }
        recipePages.clear()
    }

    // MARK: A book

    /// What was found for a book whose form is open again.
    func awayMatches(for book: Book.ID) -> [BookLookUp.Found] {
        for result in vault.away.results { if case .book(let kept, let found)? = result.finding, kept.book.id == book { return found } }
        return []
    }

    /// Its form was closed, saved or not, so what was found for it has been seen.
    func closeAwayBook(_ book: Book.ID) {
        guard state == .unlocked else { return }
        for result in vault.away.results { if case .book(let kept, _)? = result.finding, kept.book.id == book { putAwayResult(result.id) } }
    }
}
