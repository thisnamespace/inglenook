import Foundation
import InglenookCore

// "Add dentist Friday at 9": done, said back, with Undo (`WhenIAsk`, agreed 2 Jan 2027). Where it isn't clear enough for
// that, or the person chose to be asked first, it is said back and a yes does it (Michael's decision, 30 Dec 2026).
// Which of the two, or whether only a tap will do, is `SpokenYes` in the core. This tells it what is true here and now.
// Every change still passes `ActionValidator`, as it is asked about and again as it is made, and one that is asked about
// has its card with Confirm and Skip under the question all along.
extension AppModel {
    // MARK: Asking

    /// Settings, AI, When I ask, at Do it and tell me.
    private var doesAtOnce: Bool { vault.app.whenIAsk == .doIt }

    /// Does what the person asked for and says so, or ends the answer with it said back in full and the question a yes
    /// answers. Leaves it as it is when they didn't ask for it, or when only the tap will do.
    func askForYes(in result: inout AskResult, asked: String, exchange id: Exchange.ID, spoken: Bool) async {
        let items = result.proposed.compactMap { id in pending.first { $0.id == id } }
        // A new skill waits in Settings, and only there.
        guard !items.isEmpty, items.count == result.proposed.count, result.proposedSkills == 0 else { return }
        let index = exchanges.firstIndex { $0.id == id } ?? 0
        if items.allSatisfy({ $0.action.tool == HomeTools.control }) {
            // Something for the home that an AI worked out. One it only suggests keeps its card.
            guard doesAtOnce, SpokenYes.why(room) == nil, items.allSatisfy({ SpokenYes.asksAtHome($0.summary, in: asked) && $0.proposer.isBrain && !$0.action.fromMail && !$0.action.fromOthers }) else { return }
            await doAtOnce(items, in: &result, asked: asked, spoken: spoken)
            return
        }
        let isCorrecting = index > 0 && exchanges[index - 1].result?.readBack != nil
        guard SpokenYes.wasAskedFor(items.map(\.action), in: asked, correcting: isCorrecting) else { return }
        if doesAtOnce, mayGoAtOnce(items, asked: asked) {
            await doAtOnce(items, in: &result, asked: asked, spoken: spoken)
            return
        }
        guard let place = talkPlaces.inFront, case .word(let kind, let question) = standing(of: items) else { return }
        result.reply = SpokenYes.reply(result.reply, to: asked, then: question)
        result.readBack = question
        offerToMake(items.map(\.id), kind: kind, question: question, place: place, after: id)
    }

    private func doAtOnce(_ items: [PendingAction], in result: inout AskResult, asked: String, spoken: Bool) async {
        guard let (made, said) = await makeThem(items.map(\.id)) else { return }
        // One that failed keeps its card, under the words that say why.
        result.proposed.removeAll { id in !pending.contains { $0.id == id } }
        result.doneForYou += made
        let hint = spoken && made.contains { $0.undo != nil } ? " " + UndoWords.hint : ""
        result.reply = SpokenYes.reply(result.reply, to: asked, then: said + hint)
    }

    /// Whether these are done there and then: a yes would be enough, and the words leave nothing to ask. Another card
    /// waiting doesn't matter here, as there is no yes that could be for it.
    private func mayGoAtOnce(_ items: [PendingAction], asked: String) -> Bool {
        guard case .word(let kind, _) = standing(of: items, alone: true), SpokenYes.mayBeDoneAtOnce(kind) else { return false }
        return items.allSatisfy { item in
            SpokenYes.isClear(spokenChange(item), in: asked, others: others(than: item), now: Date(), calendar: .current)
        }
    }

    /// What else the words could have meant: the events still to come, or the other reminders, by name.
    private func others(than item: PendingAction) -> [String] {
        let a = item.action.arguments
        if let id = a["eventID"] { return events.filter { $0.id != id && $0.end > Date() }.map(\.title) }
        if let id = a["reminderID"] { return reminders.filter { $0.id != id && !$0.isDone }.map(\.title) }
        return []
    }

    private func offerToMake(_ ids: [PendingAction.ID], kind: OfferKind, question: String, place: TalkPlaces.Place, after turn: Exchange.ID) {
        offer(SpokenOffer(kind), after: turn, wasAsked: true) { model in
            model.pending.removeAll { ids.contains($0.id) }
            return SpokenYes.left
        } accept: { model, _, spoken in
            await model.makeAsAsked(ids, spoken: spoken)
        }
        liveOffer?.asks = AskedChanges(ids: ids, question: question, place: place)
    }

    /// Whether a yes is enough for these cards as things are now.
    /// - Parameter alone: no yes is being asked for, so nothing else waiting could be meant by it.
    private func standing(of items: [PendingAction], alone: Bool = false) -> SpokenYes.Standing {
        var room = self.room
        if alone { room.waiting = items.count }
        return SpokenYes.standing(items.map { spokenChange($0) }, in: room, policy: vault.policy, level: vault.app.spokenYes)
    }

    private var room: SpokenYes.Room {
        SpokenYes.Room(isUnlocked: state == .unlocked, isShared: docked != nil || dayDesk.sitter != nil || isUpForTheRoom, isChilds: vault.costAsker == .child,
                       isPrivateChat: privateChat != nil, waiting: pending.count)
    }

    /// Calendar's Everyone is on screen with Keep screen on, for whoever is in the room.
    private var isUpForTheRoom: Bool {
        #if os(iOS)
        ScreenAwake.isForTheRoom
        #else
        false
        #endif
    }

    private func spokenChange(_ item: PendingAction) -> SpokenYes.Change {
        let facts = sources.facts(of: item.action, personTags: vault.personTags)
        var isShared = facts.calendarID.map { vault.sharedWithOthers.contains($0) } ?? false
        // The shopping list may be kept in step with one of the person's own lists that others see.
        if item.action.tool == MealProposal.shopTool {
            isShared = vault.shoppingIsSharedOutside
        }
        if item.action.tool == BuildTools.chore { isShared = choreListID(item.action).map { vault.sharedWithOthers.contains($0) } ?? false }
        let isDelete = SpokenYes.deletes.contains(item.action.tool)
        return SpokenYes.Change(action: item.action, proposer: item.proposer, place: facts.place, title: facts.title, isSharedOutside: isShared,
                                hasGuests: facts.hasGuests, isFromOthers: facts.isFromOthers, repeats: facts.repeats, copies: max(copies(of: item).count, 1),
                                sentence: cardSentence(item.action), start: facts.start, isAllDay: facts.isAllDay,
                                // EventKit has no way to tell whether there is a file, so there may always be one.
                                keptForUndo: isDelete && canKeepCopy(of: item.action.arguments["eventID"] ?? ""), mayHoldFile: true)
    }

    /// Said as the card says it, or not at all: a dinner that can't be planned is the card's to explain.
    private func cardSentence(_ action: ProposedAction) -> String? {
        switch action.tool {
        case MealProposal.planTool:
            (try? MealProposal.plan(from: action.arguments, book: vault.meals, profiles: vault.profiles, now: Date(), calendar: .current))
                .map { MealProposal.sentence(for: $0, profiles: vault.profiles, calendar: .current) }
        case BuildTools.chore: choreSentence(action)
        case ProfileBook.addTool: sentence(for: action)
        default: nil
        }
    }

    // MARK: The answer

    /// False once every card an offer was for has been tapped, so that a yes is no longer about it.
    func stillWaits(_ live: LiveOffer) -> Bool {
        guard let asks = live.asks else { return true }
        return pending.contains { asks.ids.contains($0.id) }
    }

    /// Why a yes to this no longer does it, in words to say, or nil when it does.
    func whyNotByWord(_ asks: AskedChanges, isCutShort: Bool) -> String? {
        guard SpokenYes.isFresh(asked: asks.askedAt, now: Date()) else { return SpokenYes.tooLate }
        guard talkPlaces.inFront == asks.place else { return SpokenYes.elsewhere }
        guard !isCutShort else { return SpokenYes.notHeard }
        let items = asks.ids.compactMap { id in pending.first { $0.id == id } }
        guard items.count == asks.ids.count else { return SpokenYes.changed }
        switch standing(of: items) {
        case .tap(let why): return why
        // Said again now, it has to come out the same: the calendar it goes in, or the event itself, may have changed.
        case .word(_, let question): return question == asks.question ? nil : SpokenYes.changed
        }
    }

    /// Why cards that weren't said back need the tap, where that is more than "That's a change". One that is no longer
    /// allowed says so when it is tapped, with the way to change it.
    func whyItNeedsATap(_ cards: [PendingAction.ID]) -> String? {
        let items = cards.compactMap { id in pending.first { $0.id == id } }
        for item in items {
            if case .denied = ActionValidator.decide(item.action, policy: vault.policy, from: item.proposer) { return nil }
        }
        guard !items.isEmpty, case .tap(let why) = standing(of: items) else { return nil }
        return why
    }

    /// Says that a yes isn't enough, with the cards under the words.
    func needsTap(_ ids: [PendingAction.ID], why: String, from turn: Exchange.ID?, shown: String, spoken: Bool) {
        if let turn { takeCards(ids, from: turn) }
        tell(why, asked: shown, spoken: spoken, cards: ids.filter { id in pending.contains { $0.id == id } })
    }

    /// Makes them, each checked by `ActionValidator` again, and says what was done. One that fails keeps its card.
    private func makeAsAsked(_ ids: [PendingAction.ID], spoken: Bool) async -> OfferOutcome {
        guard let (made, words) = await makeThem(ids) else { return .done }
        let isToUndo = spoken && made.contains { $0.undo != nil }
        return .sayThen(isToUndo ? words + " " + UndoWords.hint : words) { model, turn in model.setDone(made, for: turn) }
    }

    /// What was made, and what to say of it. Nil once Inglenook has locked.
    private func makeThem(_ ids: [PendingAction.ID]) async -> (made: [DoneForYou], words: String)? {
        let mark = openMark
        var made: [DoneForYou] = [], said: [String] = []
        for id in ids {
            guard stillOpen(mark) else { return nil }
            guard let item = pending.first(where: { $0.id == id }) else { continue }
            if case .denied(let reason) = ActionValidator.decide(item.action, policy: vault.policy, from: item.proposer) {
                said.append(reason)
                continue
            }
            // A delete by a yes never goes without a copy. One before it may have shown that none can be saved.
            if SpokenYes.deletes.contains(item.action.tool), saysNoCopyKept {
                said.append(SpokenYes.tap(SpokenYes.noCopy))
                continue
            }
            // Said in full while the event is still as it was.
            let inFull = SpokenYes.made(spokenChange(item), now: Date(), calendar: .current)
            pending.removeAll { $0.id == id }
            do {
                let outcome = try await performMarked(item.action, from: item.proposer, by: item.by)
                said.append(inFull ?? outcome.message)
                made.append(DoneForYou(summary: outcome.message, undo: outcome.undo, made: outcome.made, byWord: true, action: item.action))
            } catch {
                if stillOpen(mark) { pending.append(item) }
                said.append(error.localizedDescription)
            }
        }
        guard stillOpen(mark) else { return nil }
        return (made, said.map { Self.sentence($0) }.joined(separator: " "))
    }

    private static func sentence(_ words: String) -> String {
        guard let last = words.last, !".!?".contains(last) else { return words }
        return words + "."
    }

    // MARK: Undo, in words

    /// "Undo", "No, take it off" and the like, to what the last turn added, or to the last tap that
    /// has an Undo. False for anything else.
    func undoesLast(_ asked: String, shown: String, spoken: Bool) async -> Bool {
        let made = (exchanges.last?.result?.doneForYou ?? []).filter { canUndo($0) }
        // What was tapped since, such as a delete, if that came last.
        if UndoWords.asks(asked), let words = ResultDesk.shared.takeBackLast(after: made.map(\.date).max()) {
            liveOffer = nil
            tell(UndoWords.takingBack(words), asked: shown, spoken: spoken)
            return true
        }
        guard !made.isEmpty else { return false }
        // "Stop" or "cancel that", straight after something was done as it was asked for.
        let stopsIt = made.contains(where: \.byWord) && liveOffer?.after != exchanges.last?.id && UndoWords.stopsIt(asked)
        if UndoWords.asks(asked) || stopsIt {
            liveOffer = nil
            var problems: [String] = []
            for item in made.reversed() {
                let said = await undo(item)
                if !undone.contains(item.id) { problems.append(Self.sentence(said)) }
            }
            guard state == .unlocked else { return true }
            tell(problems.isEmpty ? UndoWords.done : problems.joined(separator: " "), asked: shown, spoken: spoken)
            return true
        }
        // A plain no, with nothing on offer that it could be for.
        guard UndoWords.isPlainNo(asked), liveOffer?.after != exchanges.last?.id else { return false }
        // The turn that says so has the Undo now, so that "undo" still finds it.
        let turn = tell(UndoWords.how, asked: shown, spoken: spoken)
        setDone(made, for: turn)
        return true
    }

    /// What the last thing said has just added, while it can be undone, for the foot of the screen.
    var justMadeByWord: [DoneForYou] {
        (exchanges.last?.result?.doneForYou ?? []).filter { $0.byWord && canUndo($0) }
    }

    // MARK: Read here, with no brain

    /// "Add milk to the shopping list": straight on Inglenook's own list, with Undo. It needs no brain, no access to
    /// Reminders and no yes, as "We're out of milk" doesn't. On a child's device, or where people outside the family see
    /// the list, it waits on a card for a tap.
    func answerShopping(_ asked: String, exchange id: Exchange.ID, spoken: Bool) -> Bool {
        guard let names = HouseWords.shopping(asked, book: vault.house) else { return false }
        if let why = SpokenYes.whyShoppingWaits(isSharedOutside: vault.shoppingIsSharedOutside, isChilds: vault.costAsker == .child) {
            let action = ProposedAction(tool: MealProposal.shopTool, arguments: ["text": names.joined(separator: ", ")])
            let item = PendingAction(action: action, summary: MealProposal.shoppingSentence(names), from: nil, ownShopping: names)
            pending.append(item)
            privateChat?.proposed(item.id)
            liveOffer = nil
            answer(id, reply: why, web: nil, plainly: true, proposed: [item.id])
            sayPlain(why, spoken: spoken)
            return true
        }
        let shopped = shopAsAsked(names)
        answer(id, reply: shopped.words, web: nil, plainly: true)
        setDone([shopped.made].compactMap { $0 }, for: id)
        sayPlain(shopped.words, spoken: spoken)
        return true
    }

    /// Puts these on the shopping list. Says which were on it already, and how to take the rest off again.
    func shopAsAsked(_ names: [String]) -> (words: String, made: DoneForYou?) {
        var outcome: (added: [UUID], already: [String]) = ([], [])
        let lines = names.map { $0.prefix(1).uppercased() + $0.dropFirst() }
        setMeals { outcome = $0.list.add(lines, reason: .added(by: nil)) }
        let before = Set(outcome.already.map { GroceryBuilder.key(for: $0) })
        let words = HouseSays.added(names.filter { !before.contains(GroceryBuilder.key(for: $0)) }, already: outcome.already)
        guard !outcome.added.isEmpty else { return (words, nil) }
        return (words, DoneForYou(summary: words, undo: .removeGroceryItems(ids: outcome.added), byWord: true))
    }

    /// "Add dentist Friday at 9" and "Remind me to ring Gran at 6", and "Make it ten" to one just read back. The words
    /// are the person's own and nothing else is looked at, so a yes can add it. False for anything not wholly
    /// understood, or where the calendar or Reminders may not be written to: that goes on as it always did.
    /// - Parameter handedOver: the words were pasted, or came from Siri or a Shortcut, so they may be someone else's. They
    ///   are read the same way, and go on a card that only a tap adds, whatever was chosen (rule 4).
    func answerOwnAdd(_ asked: String, exchange id: Exchange.ID, spoken: Bool, handedOver: Bool = false) async -> Bool {
        #if DEBUG
        // A UI test's scripted brain is there to be asked, but for the one about this.
        if isUITest, UITestBrain.mode == .scripted, !ProcessInfo.processInfo.arguments.contains("-InglenookReadsAdds") { return false }
        #endif
        let now = Date(), calendar = Calendar.current
        let index = exchanges.firstIndex { $0.id == id } ?? 0
        let before = index > 0 ? exchanges[index - 1].id : nil
        // "No, make it ten" to what was done a moment ago: that is taken back, and done again as it should have been.
        if doesAtOnce, !handedOver, index > 0, let last = exchanges[index - 1].result?.doneForYou, last.count == 1,
           let wrong = last.first, wrong.byWord, canUndo(wrong), let was = wrong.action,
           let changed = SaidToAdd.corrected(asked, was, now: now, calendar: calendar), mayAddAtOnce(changed) {
            let said = await undo(wrong)
            guard undone.contains(wrong.id) else {
                answer(id, reply: Self.sentence(said), web: nil, plainly: true)
                sayPlain(Self.sentence(said), spoken: spoken)
                return true
            }
            await addAsAsked(changed, exchange: id, spoken: spoken)
            return true
        }
        var replaced: PendingAction?
        var action: ProposedAction
        if !handedOver, let live = liveOffer, let asks = live.asks, asks.ids.count == 1, live.after == before,
           let item = pending.first(where: { $0.id == asks.ids[0] }), let changed = SaidToAdd.corrected(asked, item.action, now: now, calendar: calendar) {
            replaced = item
            action = changed
        } else if let read = SaidToAdd.read(asked, people: vault.people, now: now, calendar: calendar) {
            action = read
        } else {
            return false
        }
        if handedOver { action.fromOthers = true }
        let decision = ActionValidator.decide(action, policy: vault.policy, from: replaced?.proposer ?? .onDeviceBrain)
        switch decision {
        case .denied, .run: return false
        case .runAndTell, .needsConfirmation: break
        }
        let sorted = RepeatedProposals.sorting([action], events: events, reminderTitles: reminders.map(\.title), calendar: calendar)
        if replaced == nil, let already = sorted.already.first {
            answer(id, reply: Self.sentence(already), web: nil, plainly: true)
            sayPlain(Self.sentence(already), spoken: spoken)
            return true
        }
        // The person chose Allow and tell me for this, so it is made and said. A private chat always asks.
        if decision == .runAndTell, replaced == nil, privateChat == nil {
            await addAsAsked(action, exchange: id, spoken: spoken)
            return true
        }
        guard case .success(let summary) = self.summary(for: action, askedBy: "Inglenook") else { return false }
        let item = PendingAction(action: action, summary: summary, from: nil, proposer: replaced?.proposer ?? .onDeviceBrain, by: replaced?.by)
        if let replaced { pending.removeAll { $0.id == replaced.id } }
        pending.append(item)
        privateChat?.proposed(item.id)
        liveOffer = nil
        let words: String, change = spokenChange(item)
        if doesAtOnce, !handedOver, mayAddAtOnce(action) {
            pending.removeAll { $0.id == item.id }
            await addAsAsked(action, exchange: id, spoken: spoken)
            return true
        }
        if let place = talkPlaces.inFront, case .word(let kind, let question) = standing(of: [item]) {
            words = question
            answer(id, reply: words, web: nil, plainly: true, proposed: [item.id])
            setReadBack(question, for: id)
            offerToMake([item.id], kind: kind, question: question, place: place, after: id)
        } else {
            words = whyItNeedsATap([item.id]) ?? OfferKind.change.tapWords
            answer(id, reply: words, web: nil, plainly: true, proposed: [item.id])
        }
        // Told to the brain with the next question, so "and one for Sam as well" means something. Never the calendar's name.
        if let told = SpokenYes.question(for: [change], sayingPlace: false, now: now, calendar: calendar) {
            remember(id, question: asked, reply: told, for: brain(for: .ask).kind)
        }
        sayPlain(words, spoken: spoken)
        return true
    }

    /// The same for what plain code read in full from the person's own words, which are clear by then.
    private func mayAddAtOnce(_ action: ProposedAction) -> Bool {
        guard case .word(let kind, _) = standing(of: [PendingAction(action: action, summary: "", from: nil)], alone: true) else { return false }
        return SpokenYes.mayBeDoneAtOnce(kind)
    }

    private func addAsAsked(_ action: ProposedAction, exchange id: Exchange.ID, spoken: Bool) async {
        let mark = openMark
        let words: String
        var made: [DoneForYou] = []
        do {
            let inFull = SpokenYes.made(spokenChange(PendingAction(action: action, summary: "", from: nil)), now: Date(), calendar: .current)
            let outcome = try await perform(action)
            words = Self.sentence(inFull ?? outcome.message) + (spoken && outcome.undo != nil ? " " + UndoWords.hint : "")
            made = [DoneForYou(summary: outcome.message, undo: outcome.undo, byWord: true, action: action)]
        } catch {
            words = Self.sentence(error.localizedDescription)
        }
        guard stillOpen(mark) else { return }
        answer(id, reply: words, web: nil, plainly: true)
        setDone(made, for: id)
        sayPlain(words, spoken: spoken)
    }

    private func sayPlain(_ words: String, spoken: Bool) {
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
    }
}
