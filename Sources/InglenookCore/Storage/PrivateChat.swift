import Foundation

// A private chat (Michael, 26 and 30 Dec 2026): a conversation that is never saved. Everything about it is held
// here, in memory, and it goes when the person ends it or Inglenook locks. It is not `Codable`, so it can't be
// put in the vault, and what is kept as Inglenook locks is worked out below: the ordinary changes that were
// waiting already, and nothing of the chat. What a brain off the device was sent, its company may still hold,
// so the screen says so. The Sent log lists each send, as always, without the words of a web search.

/// The private chat that is open, in memory only.
public struct PrivateChat: Sendable, Equatable, Identifiable {
    /// What became of the conversation that was open before it.
    public enum Before: Sendable, Equatable, CaseIterable {
        case nothing
        /// On the list of past conversations, as it was. It opens again when this one ends.
        case listed
        /// Held in memory until this one ends, since conversations last only until a lock.
        case setAside
    }

    /// A new one for each chat, so an answer that comes late is never put in another.
    public let id = UUID()
    public var before: Before
    /// Which past conversation was open before it, to go back to. Nil when none was, or it was only set aside.
    public var cameFrom: PastConversation.ID?
    /// When the ordinary changes still waiting for a tap were first kept.
    public var waitingSince: Date?
    /// The changes its answers proposed. They go with it, unless they were confirmed.
    public private(set) var changes: Set<UUID> = []
    /// Its last web search with the words that went, for "What did you send?".
    public var lastSearch: EgressRecord?

    public init(before: Before = .nothing, cameFrom: PastConversation.ID? = nil, waitingSince: Date? = nil) {
        self.before = before
        self.cameFrom = cameFrom
        self.waitingSince = waitingSince
    }

    public mutating func proposed(_ change: UUID) { changes.insert(change) }

    /// All that goes into the vault of what is in Ask while this is open: the ordinary changes waiting for a tap,
    /// with no turn, no conversation and nothing it proposed.
    /// - Parameters:
    ///   - pending: every change waiting for a tap.
    ///   - shown: those under the chat's own answers.
    public func kept(of pending: [KeptPending], shown: Set<UUID>, now: Date) -> KeptThread {
        let its = changes.union(shown)
        return KeptThread(touchedAt: waitingSince ?? now, pending: pending.filter { !its.contains($0.id) })
    }
}

extension Vault {
    /// Whether this device has private chats: not a child's own. The one place that decides it, for the menu, for what
    /// is said or typed, and for one that is open when the device becomes a child's.
    public var offersPrivateChats: Bool { profiles.ownerProfile?.stage != .child }
}

extension KeptPlace {
    /// The place as it is kept while a private chat is open: without the question being typed, or a form, which
    /// could have been opened from the chat with its words in it.
    public func withoutPrivateChat() -> KeptPlace {
        var place = self
        place.askDraft = nil
        place.form = nil
        return place
    }
}

extension EgressRecord {
    /// The line a private chat leaves for a web search: when it went, where and how much, and no words.
    public var withoutSearchWords: EgressRecord {
        var line = self
        line.sentText = nil
        line.searches = nil
        return line
    }
}

/// "Private chat", "Let's talk privately", "Don't save this", and the way out, said or typed. Plain code, and only
/// when that is what the words say: "private chat with Gran at 5" is about something else.
public enum PrivateChatAsk: Sendable, Equatable {
    /// - Parameter then: what was said with it, to be asked in the private chat. "Don't save this: is Sam's cough
    ///   getting worse?" is a question as well, and it mustn't be kept.
    case start(then: String?)
    case end
    /// "Is this private?"
    case isItPrivate

    /// Words that lead into it.
    private static let openings = [
        "please ", "ok ", "ok, ", "okay ", "okay, ", "right ", "right, ", "actually ", "actually, ", "now ", "can we ", "could we ", "can i ", "could i ",
        "can you ", "could you ", "i want to ", "i want ", "i'd like to ", "i'd like ", "i would like to ", "i would like ", "let's ", "lets ", "let us ", "shall we "
    ]
    private static let chats = [
        "start a private chat", "start a new private chat", "start private chat", "open a private chat", "have a private chat", "new private chat", "a private chat",
        "private chat", "start a private conversation", "have a private conversation", "a private conversation", "private conversation", "talk privately", "speak privately",
        "chat privately", "talk in private", "speak in private", "chat in private", "go private"
    ]
    private static let unsaved = [
        "don't save this chat", "don't save this conversation", "don't save any of this", "don't save this", "do not save this chat", "do not save this conversation",
        "do not save any of this", "do not save this", "don't keep this chat", "don't keep this conversation", "do not keep this chat", "do not keep this conversation",
        "off the record"
    ]
    private static let ends: Set<String> = {
        var all: Set<String> = []
        for way in ["end", "stop", "close", "finish", "leave"] {
            for what in ["private chat", "the private chat", "this private chat", "private conversation", "the private conversation"] { all.insert("\(way) \(what)") }
        }
        return all
    }()
    /// These only mean it while one is open.
    private static let endsWhenOpen: Set<String> = ["end chat", "end the chat", "end this chat", "end the conversation", "end this conversation", "stop being private"]
    private static let questions: Set<String> = [
        "is this private", "is this a private chat", "is this chat private", "is this conversation private", "are we in a private chat", "is this being saved",
        "is this saved", "are you saving this", "do you save this", "will this be saved", "is any of this saved"
    ]
    private static let politeness: Set<String> = ["please", "thanks", "thank you", "now", "then"]
    private static let marks: Set<Character> = [",", ".", ":", ";", "!", "?", "-", "\u{2013}", "\u{2014}"]

    /// - Parameter isOpen: a private chat is open now.
    public static func read(_ text: String, isOpen: Bool) -> PrivateChatAsk? {
        let said = Array(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !said.isEmpty else { return nil }
        // A letter for a letter, so a place in this is the same place in what was said.
        let line = said.map { character -> Character in
            if character == "\u{2019}" || character == "\u{2018}" { return "'" }
            if character.isWhitespace { return " " }
            let small = String(character).lowercased()
            return small.count == 1 ? Character(small) : character
        }
        let from = afterOpenings(line)
        let whole = tidied(line[from...])
        if ends.contains(whole) || (isOpen && endsWhenOpen.contains(whole)) { return .end }
        if questions.contains(whole) { return .isItPrivate }
        for phrase in chats + unsaved {
            guard starts(line, at: from, with: phrase) else { continue }
            let rest = from + phrase.count
            if let then = whatFollows(rest, in: line, said: said, isAboutSaving: unsaved.contains(phrase)) { return .start(then: then.isEmpty ? nil : then) }
        }
        return saidLast(line, said: said).map { .start(then: $0.isEmpty ? nil : $0) }
    }

    private static func afterOpenings(_ line: [Character]) -> Int {
        var from = 0
        while let opening = openings.filter({ starts(line, at: from, with: $0) }).max(by: { $0.count < $1.count }) { from += opening.count }
        return from
    }

    private static func starts(_ line: [Character], at place: Int, with words: String) -> Bool {
        line.count >= place + words.count && line[place..<(place + words.count)].elementsEqual(words)
    }

    /// The words alone, less a full stop or a "please" at the end.
    private static func tidied(_ line: ArraySlice<Character>) -> String {
        var words = String(line.filter { !marks.contains($0) }).split(separator: " ").joined(separator: " ")
        while let polite = politeness.first(where: { words.hasSuffix(" " + $0) }) { words.removeLast(polite.count + 1) }
        return words
    }

    /// What was said after the words that ask for it: empty for nothing, and nil when they go on to mean something else.
    private static func whatFollows(_ place: Int, in line: [Character], said: [Character], isAboutSaving: Bool) -> String? {
        let rest = line[place...]
        let left = tidied(rest)
        if left.isEmpty || politeness.contains(left) { return "" }
        guard let next = rest.first(where: { $0 != " " }) else { return "" }
        if marks.contains(next) {
            var start = place
            while start < line.count, line[start] == " " || marks.contains(line[start]) { start += 1 }
            return String(said[start...])
        }
        // "Let's talk privately about Sam's school".
        if !isAboutSaving, starts(line, at: place, with: " about ") { return "I want to talk" + String(said[place...]) }
        if isAboutSaving, starts(line, at: place, with: " but ") { return String(said[(place + 5)...]) }
        return nil
    }

    /// "I'm worried about Sam, don't save this." Empty when there was no more to it than "Well, don't save this".
    private static func saidLast(_ line: [Character], said: [Character]) -> String? {
        var end = line.count
        while end > 0, line[end - 1] == " " || marks.contains(line[end - 1]) { end -= 1 }
        if String(line[..<end]).hasSuffix(" please") { end -= 7 }
        for phrase in unsaved where end > phrase.count && starts(line, at: end - phrase.count, with: phrase) {
            var stop = end - phrase.count
            let before = String(line[..<stop])
            let isApart = before.last(where: { $0 != " " }).map(marks.contains) ?? false
            let joining = [" but ", " and ", " please "].first { before.hasSuffix($0) }
            guard isApart || joining != nil else { continue }
            if let joining { stop -= joining.count }
            // A question keeps its mark.
            while stop > 0, line[stop - 1] == " " || (marks.contains(line[stop - 1]) && line[stop - 1] != "?") { stop -= 1 }
            let words = String(said[..<stop])
            return words.split(separator: " ").count > 1 ? words : ""
        }
        return nil
    }
}

/// What a private chat says of itself, on the screen and out loud.
public enum PrivateChatWords {
    public static let title = "This is a private chat"
    public static let goes = "Nothing said here is saved or learned from. It goes when you end it or Inglenook locks."
    public static let sentLog = "The Sent log lists each send, without the words of a web search."
    public static let changes = "A change you confirm is a real one, and it stays."
    /// Under its name in the menu, before it is started.
    public static let menu = "Never saved. It goes when you end it or Inglenook locks"
    /// Said as it starts, before anything else is.
    public static let now = "This is a private chat now. None of it is saved, and it goes when you end it or Inglenook locks."
    public static let again = "A new private chat. The one before has gone."
    public static let alreadyOpen = "This is a private chat already. None of it is saved."
    public static let notOpen = "There's no private chat open."
    public static let askToKeep = "That would be kept after this private chat ends. Shall I keep it?"
    /// Before an offer that would keep something, such as "Shall I add it to yours?".
    public static let wouldStay = "If you say yes to this, it stays after the private chat ends."
    public static let leftOut = "OK, that isn't kept."
    /// After an answer whose brain asked to remember something nobody had asked it to.
    public static let notRemembered = "Nothing was remembered from this, as it's a private chat."
    public static let nothingSearched = "I haven't sent a web search in this private chat."

    /// Told to the brain, so it doesn't offer to remember what it hears.
    public static let manner = "This is a private chat that is never saved. Propose memory.save or profiles.add only if the person asks for exactly that in this question, and never propose a skill."

    /// Who answers, and who may still hold what they were sent.
    /// - Parameter asked: the brains it has gone to already, such as one tapped after another couldn't answer.
    public static func brain(_ kind: BrainKind, asked: [BrainKind] = []) -> String {
        let answers = kind == .onDevice ? "\(kind.name) answers, on this device." : "\(kind.name) answers."
        return ([answers] + holders([kind] + asked)).joined(separator: " ")
    }

    private static func holders(_ kinds: [BrainKind]) -> [String] {
        var companies: [String] = []
        for kind in kinds where kind.leavesDevice && kind != .privateCloud {
            let company = ConsentBook.recipient(kind)
            if !companies.contains(company) { companies.append(company) }
        }
        var lines: [String] = []
        if !companies.isEmpty { lines.append("\(Recipients.list(companies)) may still hold what \(companies.count == 1 ? "it was" : "they were") sent.") }
        if kinds.contains(.privateCloud) { lines.append("Apple says it keeps nothing it is sent.") }
        return lines
    }

    /// Where what was said before is. Nil when there was nothing.
    public static func before(_ before: PrivateChat.Before) -> String? {
        switch before {
        case .nothing: nil
        case .listed, .setAside: "What you said before this comes back when you end it, as it was."
        }
    }

    /// Said out loud as it starts.
    public static func started(_ kind: BrainKind, before was: PrivateChat.Before) -> String {
        [now, brain(kind), before(was)].compactMap { $0 }.joined(separator: " ")
    }

    /// Asked for on a device that has none (`Vault.offersPrivateChats`).
    /// - Parameter withQuestion: something to ask came with it. It isn't asked, since it was not to be kept.
    public static func notHere(withQuestion: Bool) -> String {
        "This device doesn't have private chats, so this is an ordinary conversation" + (withQuestion ? ", and I haven't asked or kept what you just said." : ".")
    }

    /// "Is this private?", in an ordinary conversation.
    /// - Parameter offersPrivate: whether this device has private chats to say so of.
    public static func ordinary(_ keep: ConversationKeep, offersPrivate: Bool) -> String {
        let kept = switch keep {
        case .untilLock: "This conversation isn't saved, and goes when Inglenook locks, but what you ask me to keep is kept."
        case .forever: "This conversation is kept on this device until you delete it."
        case .oneHour, .oneDay, .oneWeek, .thirtyDays: "This conversation is kept on this device for \(keep.label) after its last message."
        }
        return offersPrivate ? kept + " Say private chat for one that is never saved." : kept
    }
}

extension PrivateChat {
    /// How the last one ended, until it has been read. It says nothing of what was in it.
    public enum Ended: Sendable, Equatable {
        /// - Parameter changes: how many it had proposed that nobody confirmed.
        case byPerson(changes: Int, before: Before)
        case byLock

        public var words: String {
            switch self {
            case .byLock: return "Your private chat went when Inglenook locked. None of it was saved."
            case .byPerson(let changes, let before):
                var words = "The private chat has ended. None of it was saved."
                if changes > 0 { words += " \(changes) \(changes == 1 ? "change" : "changes") you hadn't confirmed went with it." }
                if before != .nothing { words += " This is the conversation from before." }
                return words
            }
        }
    }
}

/// What keeps something for good, in a private chat only once the person has said yes to that.
public enum PrivateChatKeeps {
    /// What the turn before was about, for words that only mean something after it.
    public struct Before: Sendable, Equatable {
        /// It was about one moment of a story.
        public var moment: Bool
        /// It was about a child's firsts, or there was no turn before.
        public var firsts: Bool
        /// The book "How was it?" was asked of.
        public var book: Book.ID?
        public var nextWeek: NextWeekAsking?
        /// Steps were told with no place, and it asked where to.
        public var way: Bool
        /// Dinners are on offer.
        public var dinners: Bool
        /// It asked which town home is in.
        public var home: Bool

        public init(moment: Bool = false, firsts: Bool = false, book: Book.ID? = nil, nextWeek: NextWeekAsking? = nil, way: Bool = false, dinners: Bool = false,
                    home: Bool = false) {
            self.moment = moment
            self.firsts = firsts
            self.book = book
            self.nextWeek = nextWeek
            self.way = way
            self.dinners = dinners
            self.home = home
        }
    }

    /// Whether plain code would keep something from these words there and then: a story, a first, a book, a way
    /// somewhere, something for the shopping list and the like. The readers are those the conversation uses, in the
    /// same order, so the first that knows the words decides. Anything that asks first by itself isn't here.
    /// - Parameter knowsWay: whether a place goes by this name in the calendar or among the ways kept.
    public static func wouldKeep(_ text: String, after before: Before, in vault: Vault, knowsWay: (String) -> Bool = { _ in false }, now: Date,
                                 calendar: Calendar) -> Bool {
        let isGrownUp = vault.profiles.ownerProfile?.stage != .child
        if isGrownUp, let ask = StoriesAsk.read(text, in: vault, follows: before.moment, now: now, calendar: calendar) { return keeps(ask) }
        if isGrownUp, let kept = firsts(text, before, vault, now, calendar) { return kept }
        if vault.booksOpen, let ask = BookAsk.read(text, shelf: vault.books, asked: before.book, now: now, calendar: calendar) {
            switch ask {
            case .log(_, let sure): return sure
            case .thought: return true
            default: return false
            }
        }
        if isGrownUp, vault.nextWeek.isOn, let ask = NextWeekAsk.read(text, after: before.nextWeek) {
            if case .answer = ask { return true }
            return false
        }
        if let kept = way(text, before, knowsWay) { return kept }
        switch HelpWords.command(text, using: vault.whatIUse) {
        case .add, .remove: return true
        case .choose: return false
        case nil: break
        }
        if CraftStock.read(text) != nil { return true }
        if let said = HouseWords.read(text, book: vault.house, list: vault.meals.list) {
            switch said {
            case .low, .tell, .bought, .done: return true
            case .whenDue, .washing: return false
            }
        }
        if let said = ClothesWords.read(text, children: ClothesBook.children(in: vault.profiles)) {
            switch said {
            case .size, .tooSmall, .needsMore, .stillFits: return true
            case .whatSize, .whatIsNeeded: return false
            }
        }
        if vault.meals.hasDinners, case .pickOne? = EatQuestion.read(text, afterOffer: before.dinners, now: now, calendar: calendar) { return true }
        if vault.meals.pantry.isOn, let said = PantryTyped.read(text, now: now, calendar: calendar) {
            switch said {
            case .have: return true
            // Of food that isn't noted, the sentence goes on to the brain.
            case .gone(let names): if names.allSatisfy({ vault.meals.pantry.holds($0) }) { return true }
            }
        }
        return vault.travel.home == nil && HomeWords.town(in: text, asked: before.home) != nil
    }

    /// One that isn't clear when, or isn't theirs to add to, isn't kept by saying it.
    private static func keeps(_ ask: StoriesAsk) -> Bool {
        switch ask {
        case .add(let draft):
            switch draft.target {
            case .of, .family, .titled: return draft.when != nil
            case .anotherAdult, .stranger: return false
            }
        case .reword, .quiet: return true
        case .said, .lookBack, .open, .takeOut: return false
        }
    }

    private static func firsts(_ text: String, _ before: Before, _ vault: Vault, _ now: Date, _ calendar: Calendar) -> Bool? {
        switch FirstsAsk.read(text, people: vault.profiles.people, follows: before.firsts, now: now, calendar: calendar) {
        // With no child named it asks which, and waits for a tap.
        case .keep(let draft): return draft.childID != nil
        case .add: return true
        case .readOut, .lookBack, .cannotJudge: return false
        case .find, nil: return nil
        }
    }

    private static func way(_ text: String, _ before: Before, _ knows: (String) -> Bool) -> Bool? {
        if WayQuestion.read(text) != nil { return false }
        if let told = WayReader.read(text, known: knows) { return told.problem == nil && told.name != nil }
        guard before.way, WebSearchIntent.answer(text) != .no else { return nil }
        return WayReader.place(answering: text) != nil ? true : nil
    }

    // MARK: What a brain proposes

    /// Tools that keep a fact, which a brain may propose without being asked.
    private static let learning: Set<String> = ["memory.save", "profiles.add"]
    private static let asking: Set<String> = ["remember", "save", "keep", "note", "add", "put", "write", "record", "forget"]

    /// What a brain's answer may still propose: any change, a fact only when the person asked for something to be
    /// kept, and no skill, which would wait in the vault. Each change still waits for their tap.
    /// - Returns: the answer, and whether anything was left out of it.
    public static func trimmed(_ reply: BrainReply, for question: String) -> (reply: BrainReply, leftOut: Bool) {
        let words = question.lowercased().split { !$0.isLetter }
        let isAsked = words.contains { asking.contains(String($0)) }
        var left = reply
        left.skills = []
        if !isAsked {
            left.actions.removeAll { learning.contains($0.tool) }
            left.memories = []
        }
        return (left, left != reply)
    }
}
