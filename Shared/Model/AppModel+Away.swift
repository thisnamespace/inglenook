import Foundation
import InglenookCore

// Carrying on while the person is away (Michael's decision, 30 Dec 2026). The rules are in `AwayJob.swift` in
// InglenookCore, and `AwayWork` takes the turns, asks iOS for the time and seals what comes while this is locked. Here
// are the way to start something so that it goes on, what a lock and an unlock do, and where each result is looked at.
// A collection's job, which is longer than the rest, is in `AppModel+AwayCollection.swift`.

/// A screen that waits for what it started. Put away or locked, it is waited for no more, and what came of it goes on Home.
@MainActor
final class AwayWatch {
    var isHere = true
}

/// A question that goes on, and the lock it was asked before.
@MainActor
final class AwayQuestion {
    let row: AwayResult
    let mark: LockWatch.Mark
    fileprivate(set) var isAnswered = false

    fileprivate init(row: AwayResult, mark: LockWatch.Mark) {
        self.row = row
        self.mark = mark
    }
}

extension AppModel {
    // MARK: Starting something that goes on

    /// Runs what a person has just started so that it goes on if they leave. `work` has only what it is given: it reads
    /// nothing new, and anything it needs from the vault it takes before its first wait. One that finds Inglenook locked
    /// stops with `LockedMeanwhile`, and its row says so.
    /// - Parameters:
    ///   - brain: the brain it asks, which is asked one thing at a time. Nil for plain code.
    ///   - screen: who waits for it. With none, what is found once Inglenook has been left is on Home.
    ///   - found: what to keep of it when nobody was waiting any more.
    /// - Returns: what it found, or nil when it finished away and is on Home.
    func keepGoing<Found: Sendable>(_ job: AwayResult, asking brain: BrainKind? = nil, steps: Int = 1, for screen: AwayWatch? = nil,
                                    _ work: @escaping @MainActor (_ step: @escaping @MainActor (Int) -> Void) async throws -> Found,
                                    found: @escaping @MainActor (Found) -> AwayResult) async throws -> Found? {
        let mark = openMark
        // Read when the work ends: whoever asked may have gone by then.
        func isWaitedFor() -> Bool { AwayJob.isWaitedFor(stillOpen: stillOpen(mark), screen: screen?.isHere, isAway: isAway) }
        var running: Task<Found, Error>?
        let began = await awayWork.begin(job, lane: brain?.rawValue, total: steps) { running?.cancel() }
        guard began else {
            let why = awayWork.end(job.id) ?? .ended
            if isWaitedFor() { throw CancellationError() }
            fileAway(job.ended(nil, stop: why))
            return nil
        }
        let task = Task { try await work { [weak self] done in self?.awayWork.report(job.id, done: done, of: steps) } }
        running = task
        let outcome = await task.result
        let why = awayWork.end(job.id)
        switch outcome {
        case .success(let value):
            if isWaitedFor() { return value }
            var result = found(value)
            if let why { result.stop = why }
            fileAway(result)
            return nil
        case .failure(let error):
            if isWaitedFor() { throw error }
            fileAway(job.ended(nil, stop: why ?? (error is LockedMeanwhile ? .locked : .failed)))
            return nil
        }
    }

    /// Keeps what came of something, for Home. Locked, it is sealed at once and goes into the vault after Face ID.
    func fileAway(_ result: AwayResult) {
        guard !awayWork.wasForgotten(result.id) else { return }
        guard state == .unlocked else {
            awayWork.seal(.result(result))
            return
        }
        update { $0.away.put(result) }
        if case .question? = result.finding { Task { await placeAwayAnswers() } }
    }

    // MARK: A lock and an unlock

    /// As Inglenook locks: the key for what goes on, and a row for each in case it never gets to its end, with what it has
    /// so far. For the vault, before that is saved and emptied.
    func packAway() -> KeptAway {
        let going = awayWork.locking()
        var away = vault.away
        away.key = going?.key
        for row in going?.rows ?? [] {
            // A question iOS won't let go on goes back in the box, as it always has. Nothing of one is kept past a lock
            // where conversations aren't.
            if row.kind == .question, row.stop == .refused || vault.app.keepConversations == .untilLock { continue }
            away.put(row)
        }
        if let collection = lockCollectionJob() { away.put(collection) }
        packRecipePages(into: &away)
        // The pieces of what goes on are only in memory. Until they are here, the vault says who may be asked and holds the
        // most it may cost, in case Inglenook is closed first.
        guard going != nil else { return away }
        let ahead = collectionAhead(), asking = ahead.asking + awayWork.hostsToAsk
        var spending = awayWork.mostToSpend
        if let collection = ahead.spending { spending.append(collection) }
        if !spending.isEmpty || !asking.isEmpty { update { away.carried = $0.holdForAway(spending, asking: asking) } }
        return away
    }

    /// After Face ID: what came meanwhile is opened, and goes where it belongs.
    func openAway() async {
        let wasClosed = !awayWork.hasPieces, pieces = awayWork.opening(with: vault.away.key), mark = openMark
        var pictures: [(picture: ItemPicture, jpeg: Data)] = []
        if !pieces.isEmpty || !vault.away.isEmpty { update { pictures = $0.takeInAway(pieces, wasClosed: wasClosed) } }
        for one in pictures {
            await saveWaiting(NewPicture(jpeg: one.jpeg, picture: one.picture))
            guard stillOpen(mark) else { return }
        }
        await openCollectionJob()
    }

    /// The rows for Home. What is still going on isn't one of them yet.
    var awayRows: [AwayResult] {
        var rows = vault.away.waiting(besides: awayWork.queue).filter { result in
            // One whose review is open in front of them, or being added, isn't waiting.
            guard result.id == collectionJob.away?.id else { return true }
            if case .added = collectionJob.stage { return false }
            return !collectionJob.isWatched
        }
        // It has got as far as it may without them.
        if case .sites = collectionJob.stage, !collectionJob.isWatched, var asking = collectionJob.away {
            asking.asks = collectionJob.status.words
            rows.append(asking)
        }
        return rows
    }

    /// Looked at, or put away. The pictures nothing has go with the other unused files.
    func putAwayResult(_ id: AwayResult.ID) {
        if collectionJob.away?.id == id { return discardCollectionJob() }
        update { $0.away.remove(id) }
    }

    /// A letter's drafts nobody has added or skipped yet, as its screen closes. With none left it is dealt with.
    func leaveAwayLetter(_ id: AwayResult.ID, _ drafts: [CaptureDraft], things: [EmailThing]) {
        guard let kept = KeptCapture.keeping(drafts, things: things, withAmounts: !moneyLockIsOn) else { return putAwayResult(id) }
        update { $0.away.leave(id, .letter(kept), found: kept.drafts.count + (kept.things?.count ?? 0)) }
    }

    /// Settings, What Inglenook knows: Clear.
    func forgetAway() {
        if collectionJob.away != nil, !collectionJob.isWorking { discardCollectionJob() }
        update { $0.away = .nothing }
    }

    // MARK: Looking at one

    /// Where a result is looked at.
    enum AwayReview: Identifiable {
        case collection(CollectionJob.Kind, ItemCollection.ID)
        case letter(ReopenedCapture, AwayResult.ID)
        case recipes(AwayResult.ID)
        case statements(AwayResult)
        case prices(AwayResult)
        case book(KeptBook, [BookLookUp.Found], AwayResult.ID)
        case craft(Craft, children: [FamilyProfile.ID], AwayResult.ID)
        case sticker(StickerDrawing, words: String, AwayResult.ID)
        case foods(AwayResult.ID)
        case plate(AwayResult.ID)
        case dayOut
        case deal([WebResult], sent: String, AwayResult.ID)
        case conversation

        var id: String {
            switch self {
            case .collection(_, let id): "collection \(id)"
            case .letter(_, let id): "letter \(id)"
            case .recipes(let id): "recipes \(id)"
            case .statements(let result): "statements \(result.id)"
            case .prices(let result): "prices \(result.id)"
            case .book(_, _, let id): "book \(id)"
            case .craft(_, _, let id): "craft \(id)"
            case .sticker(_, _, let id): "sticker \(id)"
            case .foods(let id): "foods \(id)"
            case .plate(let id): "plate \(id)"
            case .dayOut: "day out"
            case .deal(_, _, let id): "deal \(id)"
            case .conversation: "conversation"
            }
        }
    }

    /// Opens one for the person to look at. Nothing is added, changed or sent by opening it (rule 4). Nil when what it
    /// was about has gone, and then its row goes too.
    func openAwayResult(_ result: AwayResult) async -> AwayReview? {
        guard state == .unlocked else { return nil }
        if result.asks != nil { return collectionJob.collectionID.map { AwayReview.collection(collectionJob.kind, $0) } }
        switch result.finding {
        case .collection(let kept):
            guard await showCollectionJob(kept, for: result) else {
                if collectionJob.isBusy { return collectionJob.collectionID.map { AwayReview.collection(collectionJob.kind, $0) } }
                putAwayResult(result.id)
                return nil
            }
            return .collection(collectionJob.kind, kept.collectionID)
        case .letter(let kept): return .letter(ReopenedCapture(capture: kept, form: nil, awayID: result.id), result.id)
        case .recipes(let pages, let book):
            recipePages.reopen(pages, from: book, beside: meals, for: result.id)
            return .recipes(result.id)
        case .statements, .behindMoneyLock: return .statements(result)
        case .prices: return .prices(result)
        case .book(let kept, let found): return .book(kept, found, result.id)
        case .craft(let craft, let children): return .craft(craft, children: children, result.id)
        case .sticker(let drawing, let words): return .sticker(drawing, words: words, result.id)
        case .foods(let names, let place, let needUsing):
            // What's in was switched off since, so there is nowhere for them to go, and the row goes too.
            guard meals.pantry.isOn else {
                putAwayResult(result.id)
                return nil
            }
            fridgePhoto.clear()
            fridgePhoto.place = place
            fridgePhoto.finds.add(names, from: place, needUsing: needUsing, beside: meals.pantry)
            return .foods(result.id)
        case .plate(let foods, let eaten, _):
            foodPhoto.reopen(KeptPlateFood.foods(foods), eaten: eaten, for: result.id)
            return .plate(result.id)
        case .dayOut:
            // It joins the draft, and the day opens as it stands now. Nothing is planned before a tap there.
            return carryOnDayOut() ? .dayOut : nil
        case .deal(let results, let sent): return .deal(results, sent: sent, result.id)
        case .question:
            await placeAwayAnswers()
            return .conversation
        case nil: return result.kind == .question && result.stop == nil ? .conversation : nil
        }
    }

    /// Carry on: the same again, from the tap that asks for it, with whatever was found kept. Gives the screen it goes on
    /// in, where it has one of its own.
    func carryOnAway(_ result: AwayResult) async -> AwayReview? {
        guard state == .unlocked, let again = result.again else { return nil }
        switch again {
        case .collection(let id, let job, let only): return await carryOnCollection(result, id, job: job, only: only)
        case .question(let words):
            putAwayResult(result.id)
            Task { await say(words, picksUp: false) }
            return .conversation
        case .prices:
            putAwayResult(result.id)
            Task { await checkPrices() }
            return nil
        case .book(let kept):
            putAwayResult(result.id)
            return .book(kept, [], result.id)
        case .screen: return await openAwayResult(result) ?? startScreen(for: result)
        }
    }

    /// Nothing of the file or photo was kept, so the screen it was chosen on opens for it to be chosen again.
    private func startScreen(for result: AwayResult) -> AwayReview? {
        putAwayResult(result.id)
        switch result.kind {
        case .letter: return .letter(ReopenedCapture(capture: KeptCapture(drafts: []), form: nil), result.id)
        case .recipes: return .recipes(result.id)
        case .statement: return .statements(result)
        case .dayOut:
            carryOnDayOut()
            return .dayOut
        case .photos, .collection, .book, .prices, .craft, .sticker, .fridge, .food, .deal, .question: return nil
        }
    }

    /// The statements in a result, for their screen. Nil while money is locked, or when nothing here opens them.
    func awayStatements(_ result: AwayResult) -> [Statement]? {
        switch result.finding {
        case .statements(let statements): return moneyIsLocked ? nil : statements
        case .behindMoneyLock(let sealed, _):
            guard let store = moneyOpen?.store else { return nil }
            return sealed.flatMap { store.statements(sealed: $0) ?? [] }
        default: return []
        }
    }

    // MARK: A question

    /// A question about to go to a brain or the web, so that its answer is kept if the person leaves. Nil for one that
    /// is never kept: a private chat's, one about Health or this person's books, words Siri or a Shortcut handed over, and
    /// any at all where conversations last only until a lock. It waits behind nothing, since someone is waiting for it.
    func beginAway(question words: String, sources: [ConnectorID] = [], handedOver: Bool = false, staysHere: Bool = false) async -> AwayQuestion? {
        guard state == .unlocked, privateChat == nil, !handedOver, !staysHere, vault.app.keepConversations != .untilLock else { return nil }
        let away = AwayQuestion(row: AwayResult(kind: .question, name: words, sources: sources, again: .question(words)), mark: openMark)
        // Nothing to stop here: a request that is stopped is let go of by `ask`, which looks before it reads on.
        _ = await awayWork.begin(away.row, cancel: {})
        return away
    }

    /// The answer came after a lock: it is sealed as the brain wrote it, and read once Inglenook is open.
    func fileAway(_ answer: AwayAnswer, for away: AwayQuestion) {
        away.isAnswered = true
        var row = away.row
        row.sources = answer.sources
        fileAway(row.ended(.question(answer), found: 1))
    }

    /// It is over. Answered here, that is all. Otherwise its row says why there is no answer.
    func endAway(_ away: AwayQuestion?, wasSent: Bool) {
        guard let away else { return }
        let why = awayWork.end(away.row.id)
        guard !stillOpen(away.mark), !away.isAnswered, why != .refused else { return }
        fileAway(away.row.ended(nil, stop: why ?? (wasSent ? .failed : .locked)))
    }

    /// Puts each answer that came while Inglenook was locked into the conversation, once the calendar has been read
    /// again. Not into a private chat: it waits until that has ended.
    func placeAwayAnswers() async {
        // One at a time, or an answer's changes would be put up twice. It looks again after each, for any that came since.
        guard !awayWork.isPlacing else { return }
        awayWork.isPlacing = true
        defer { awayWork.isPlacing = false }
        while state == .unlocked, privateChat == nil {
            let next = vault.away.results.first { if case .question? = $0.finding { true } else { false } }
            guard let result = next, case .question(let answer)? = result.finding, let exchange = await read(answer) else { return }
            place(exchange)
            if exchange.web == nil, let reply = exchange.result?.reply { remember(exchange.id, question: answer.question, reply: reply, for: answer.brain.kind) }
            update { $0.away.empty(result.id) }
        }
    }

    /// The conversation has been opened, so the answers put in it have been seen.
    func sawAwayAnswers() {
        for result in vault.away.results where result.kind == .question && result.stop == nil && result.finding == nil { putAwayResult(result.id) }
    }

    /// The answer with its names back in it, as `ask` would have read it. Whatever it proposes waits for a tap, whoever
    /// wrote it and whatever the grant says: nobody was here to be told (rule 4).
    private func read(_ answer: AwayAnswer) async -> Exchange? {
        var exchange = Exchange(question: ShownAsk.short(answer.question), brain: answer.brain)
        var result = AskResult(reply: "")
        result.sentTo = answer.sentTo
        result.sentSources = answer.sources
        result.sawOthers = true
        if let results = answer.results {
            result.reply = RawTags.removed(from: answer.reply.reply)
            exchange.web = WebTurn(query: answer.question, stage: .found(results), searcher: answer.brain.kind, answer: answer.found)
            exchange.result = result
            return exchange
        }
        let mark = openMark
        let read = await context(for: answer.question).items
        guard stillOpen(mark) else { return nil }
        let shown = ContextGate.filter(read, policy: vault.policy, brain: answer.brain.kind)
        var reply = answer.reply.unmasking(NameMask(labels: answer.labels))
        // What nobody asked for goes no further, as in `ask`.
        if ShownAsk.short(answer.question) == answer.question { reply = AskedForChange.kept(reply, for: answer.question, after: lastAnswer) }
        result.reply = vault.profiles.labels.restoringNames(in: reply.readable(shown: shown), people: vault.profiles.people)
        if answer.isCutOff { result.reply = CutOffReply.words(result.reply) }
        result.mentions = reply.mentioned(in: shown.filter { $0.source != .profiles && !UnreadableSource.isNote($0) })
        let tagged = MailRule.actions(in: reply, shown: shown, earlierTurnsSawOthers: true)
            .map(\.keepingDeclaredArguments)
            .map(vault.profiles.resolvingLabels(in:))
        let titles = shown.filter { $0.source == .reminders }.map(\.title)
        let sorted = RepeatedProposals.sorting(tagged, events: events, reminderTitles: titles, calendar: .current)
        result.refused += sorted.already
        let actions = await filedForHome(sorted.kept)
        guard stillOpen(mark) else { return nil }
        for action in ProposedDate.sorted(actions) {
            if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: answer.brain.proposer) {
                result.refuse(reason, changeIn: RefusedChangeWords.source(refusing: action, policy: vault.policy))
                continue
            }
            switch summary(for: action, askedBy: "The AI") {
            case .success(let words):
                let waiting = PendingAction(action: action, summary: words, from: nil, proposer: answer.brain.proposer, by: answer.brain.kind.name)
                pending.append(waiting)
                result.proposed.append(waiting.id)
            case .failure(let refusal): result.refused.append(refusal.reason)
            }
        }
        if !reply.skills.isEmpty {
            var skills = SkillsProposed()
            update { skills = SkillBook.propose(reply.skills, into: &$0.skills) }
            result.proposedSkills = skills.kept
            result.skillLine = skills.line
            result.refused += skills.notes
        }
        result.reply = RefusedChangeWords.reply(result.reply, refused: result.refused.count, madeOrWaiting: result.proposed.count + result.proposedSkills)
        exchange.result = result
        return exchange
    }
}
