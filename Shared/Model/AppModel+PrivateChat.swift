import Foundation
import InglenookCore

// Private chats (Michael, 26 and 30 Dec 2026): a conversation that is never saved. What it is, what may go into the
// vault while one is open and the words for it are `PrivateChat` in the core. This starts and ends one, and asks before
// anything said in it is kept. The shield, the consent sheet, the limits, what each brain sees and every card work in it
// as they do in any conversation.
extension AppModel {
    /// Who answers in it, and who may still hold what they were sent.
    var privateBrainLine: String {
        let asked = exchanges.compactMap { turn -> BrainKind? in
            guard turn.result?.sentTo != nil || turn.triedHost != nil else { return nil }
            return turn.web?.searcher ?? (AskAttribution.hasNoBrain(turn) ? nil : turn.brain?.kind)
        }
        return PrivateChatWords.brain(brain(for: .ask).kind, asked: asked)
    }

    /// Starts one, from the conversation's menu or in words. The conversation that was open stays as it was.
    func startPrivateChat(now: Date = Date()) {
        guard state == .unlocked, privateChat == nil, vault.offersPrivateChats else { return }
        let left = makeWayForPrivateChat(now: now)
        // Offers about ordinary conversations wait for one.
        splitOffer = nil
        splitDone = nil
        liveOffer = nil
        helpTurn = nil
        privateEnded = nil
        privateChat = PrivateChat(before: left.before, cameFrom: left.cameFrom, waitingSince: vault.keptThread?.touchedAt)
    }

    /// Ends it: its words, and the changes nobody confirmed, go from memory. There is nothing of it anywhere else to delete.
    func endPrivateChat(spoken: Bool = false) {
        guard let chat = privateChat else { return }
        let changes = dropPrivateThread()
        privateChat = nil
        bringBack(to: chat.cameFrom, waitingSince: chat.waitingSince)
        let ended = PrivateChat.Ended.byPerson(changes: changes, before: exchanges.isEmpty ? .nothing : chat.before)
        privateEnded = ended
        // A spoken conversation hears it, and listens again. Otherwise an answer still being read out stops.
        if spoken || vault.readAnswersAloud || VoicePresence.shared.handsFree {
            AnswerSpeaker.shared.speak(ended.words, voice: vault.voice, plainly: true)
        } else {
            AnswerSpeaker.shared.stop()
        }
    }

    /// What screens outside the conversation still held of these turns.
    func forgetPrivateDesks(turns: Set<Exchange.ID>) {
        helpTurn = nil
        if let turn = crafts.turn, turns.contains(turn) { crafts = CraftSession() }
        if dayOuts.isPrivate { dayOuts = DayOutSession(look: dayOuts.look + 1) }
        homePins.askedFor = nil
        homeAbilitySession.turns = homeAbilitySession.turns.filter { !turns.contains($0.key) }
    }

    // MARK: In words

    /// "Private chat", "Let's talk privately", "Don't save this", "Is this private?" and "End the private chat", in the
    /// person's own words. False for anything else, which goes on as usual.
    /// - Parameter handedOver: some of the words were pasted, or came from Siri or a Shortcut. They may start one, since
    ///   "Don't save this" is never to be missed, and what goes with them is still taken as someone else's. They end nothing.
    func answerPrivateChat(_ asked: String, shown: String, spoken: Bool, handedOver: Bool) async -> Bool {
        if privateChat != nil, !handedOver, NewConversationWords.asks(asked) {
            newConversation()
            sayPlainly(PrivateChatWords.again, spoken: spoken)
            return true
        }
        guard let said = PrivateChatAsk.read(asked, isOpen: privateChat != nil) else { return false }
        if handedOver {
            guard case .start = said else { return false }
        }
        switch said {
        case .start(let then):
            await startPrivately(then, shown: shown, spoken: spoken, handedOver: handedOver)
        case .end:
            if privateChat == nil {
                tell(PrivateChatWords.notOpen, asked: shown, spoken: spoken)
            } else {
                endPrivateChat(spoken: spoken)
            }
        case .isItPrivate:
            tell(privateChat == nil ? PrivateChatWords.ordinary(vault.app.keepConversations, offersPrivate: vault.offersPrivateChats) : PrivateChatWords.alreadyOpen, asked: shown, spoken: spoken)
        }
        return true
    }

    /// - Parameter then: a question said in the same breath, which is asked in the private chat and nowhere else.
    private func startPrivately(_ then: String?, shown: String, spoken: Bool, handedOver: Bool) async {
        if privateChat != nil {
            if let then {
                await say(then, spoken: spoken, handedOver: handedOver, picksUp: false)
            } else if let turn = keepOffer {
                // "Don't save this", to "Shall I keep it?".
                leaveOut(turn, asked: shown, spoken: spoken)
            } else {
                tell(PrivateChatWords.alreadyOpen, asked: shown, spoken: spoken)
            }
            return
        }
        guard vault.offersPrivateChats else {
            // The words that weren't to be saved aren't put in a conversation that is.
            tell(PrivateChatWords.notHere(withQuestion: then != nil), asked: then == nil ? shown : "Private chat", spoken: spoken)
            return
        }
        startPrivateChat()
        guard let then else {
            sayPlainly(PrivateChatWords.started(brain(for: .ask).kind, before: privateChat?.before ?? .nothing), spoken: spoken)
            return
        }
        // Said first, and the answer follows it.
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.wait(PrivateChatWords.now, voice: vault.voice) }
        await say(then, spoken: spoken, handedOver: handedOver, picksUp: false)
    }

    private func sayPlainly(_ words: String, spoken: Bool) {
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
    }

    // MARK: Before anything is kept

    /// Before an offer to keep something, in a private chat: that it would stay. Empty in any other.
    var staysNote: String { privateChat == nil ? "" : PrivateChatWords.wouldStay + " " }

    /// A story, a first, a book, something for the shopping list and the like, said in a private chat: it asks before it
    /// keeps it, and says that it would stay. False for anything else, which goes on as usual.
    func asksBeforeKeeping(_ asked: String, exchange id: Exchange.ID, spoken: Bool) -> Bool {
        guard privateChat != nil, let index = exchanges.firstIndex(where: { $0.id == id }) else { return false }
        let last = index > 0 ? exchanges[index - 1] : nil
        var book: Book.ID?
        if case .logged(let logged, asks: true)? = last?.books { book = logged.id }
        let before = PrivateChatKeeps.Before(moment: last?.stories?.moment != nil, firsts: last == nil || last?.firsts != nil, book: book,
                                             nextWeek: last?.nextWeek?.asked, way: last?.ways?.waiting != nil, dinners: last?.eat?.isOpen ?? false,
                                             home: last?.weather?.askedForHome ?? false)
        guard PrivateChatKeeps.wouldKeep(asked, after: before, in: vault, knowsWay: { vault.ways.knows($0, events: events) }, now: Date(), calendar: .current) else {
            return false
        }
        answer(id, reply: PrivateChatWords.askToKeep, web: nil, plainly: true)
        sayPlainly(PrivateChatWords.askToKeep, spoken: spoken)
        // Inglenook's own data, and it can be taken back, so a yes in words is enough (rule 4).
        offer(SpokenOffer(.keepFromPrivate), after: id, wasAsked: true) { _ in PrivateChatWords.leftOut } accept: { model, _, spoken in
            await model.keepFromPrivate(id, spoken: spoken)
            return .done
        }
        return true
    }

    /// The turn that asks whether to keep what was said in it, while that is the last thing said.
    var keepOffer: Exchange.ID? {
        guard let live = liveOffer, live.offer.kind == .keepFromPrivate, live.after == exchanges.last?.id else { return nil }
        return live.after
    }

    /// Yes: what was said is taken again, this time to be kept, and its answer says that it is.
    func keepFromPrivate(_ id: Exchange.ID, spoken: Bool = false) async {
        guard privateChat != nil, let turn = exchanges.first(where: { $0.id == id }) else { return }
        liveOffer = nil
        takeOut(id)
        await say(turn.instruction ?? turn.question, spoken: spoken, picksUp: false, keeping: true)
    }

    func leaveOut(_ id: Exchange.ID, asked: String, spoken: Bool = false) {
        guard keepOffer == id else { return }
        liveOffer = nil
        tell(PrivateChatWords.leftOut, asked: asked, spoken: spoken)
    }
}

#if DEBUG
/// "-InglenookSeedPrivateChat" beside "-InglenookUITestMode" opens on a private chat: "empty", as it starts; "turns", with
/// an answer from Claude and a change waiting; "keep", asking whether to keep something; or "ended". With
/// "-InglenookSeedAskThread" there is an ordinary conversation before it. In memory only, and every name is invented (rule 7).
enum PrivateChatSeed {
    static let asked: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-InglenookSeedPrivateChat") else { return nil }
        return flag + 1 < arguments.count ? arguments[flag + 1] : "empty"
    }()
}

extension AppModel {
    func seedPrivateChatIfAsked() {
        guard isUITest, let asked = PrivateChatSeed.asked else { return }
        startPrivateChat()
        switch asked {
        case "turns":
            let claude = BrainSettings(kind: .claude)
            let waiting = PendingAction(action: ProposedAction(tool: "reminders.create", arguments: ["title": "Ring the school about Ella"]),
                                        summary: "Add reminder: Ring the school about Ella", from: nil)
            pending.append(waiting)
            privateChat?.proposed(waiting.id)
            var turn = Exchange(question: "How do I tell Ella we might move house?", brain: claude)
            turn.result = AskResult(reply: "Choose a quiet moment, say what will stay the same first, and let her ask.", sentTo: claude.hosts.first, proposed: [waiting.id])
            appendExchange(turn)
        case "keep":
            let turn = Exchange(question: "We've run out of glue", brain: brain(for: .ask))
            appendExchange(turn)
            _ = asksBeforeKeeping(turn.question, exchange: turn.id, spoken: false)
        case "ended":
            endPrivateChat()
        default:
            break
        }
    }
}
#endif
