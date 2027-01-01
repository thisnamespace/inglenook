import Foundation

// Saying yes to something Inglenook has just offered, as good as tapping it (Michael, 30 Dec 2026: "Offer it
// but we should also accept verbal approval not just tap"). Plain code reads it from a table of phrases, and
// only when the whole of what was said is an answer: "yes, but add milk" is a new question. It is for offers
// about Inglenook's own data that can be undone, and for an event, a reminder or shopping the person asked for
// and has just had read back to them (`SpokenYes`). Rule 4's four kinds, money and locks at home still wait
// for a tap, whatever is said: those answer that they need one.

/// What an offer would do, which is what says whether a yes in words is enough.
public enum OfferKind: Sendable, Equatable, CaseIterable {
    // A yes in words is enough.
    /// Goes back to an earlier conversation, and asks the question there.
    case goBack
    /// Hides a calendar that holds the same events as another, in Inglenook only.
    case hideCalendar
    /// Splits one long conversation, which can be joined again.
    case splitConversation
    /// Asks the phone's own AI the question another brain couldn't answer. Nothing leaves the device.
    case phonesAI
    /// Carries on with a question that stopped at a spending limit the person set for themselves, this once.
    case overLimit
    /// Puts a dinner just offered on the plan, which one Undo takes off. A plain yes is the first of them.
    case planDinner
    /// Adds what a dinner just chosen needs to Inglenook's own shopping list, which the same Undo takes back.
    case shopForDinner
    /// Adds what was just asked to the questions for the health visitor, the nursery or the doctor.
    case addQuestion
    /// Adds a title just said to the person's own books, which Undo takes out.
    case addBook
    /// Puts something that was out of sight on Home (`WhatIUse`). It only shows it, and one line takes it off again.
    case addToHome
    /// Keeps something said in a private chat, as the person asked, which it then says it has.
    case keepFromPrivate
    /// Adds the event, the reminder or the shopping the person asked for, once it has been said back. Only
    /// `SpokenYes` gives this kind, never `of`.
    case addAsked
    /// Changes the event or the reminder the person asked to change, once it has been said back. The same.
    case changeAsked
    /// Deletes the event the person asked to delete, once it has been said back, with Undo. Only where they have left
    /// Settings, AI, What a yes can do, at the fuller level. Only `SpokenYes` gives it.
    case deleteAsked
    /// Fills in the message, the email or the invite the person asked for, once it has been said back, in iOS's own
    /// sheet. They tap Send there, so nothing has left at the yes. The same.
    case sendAsked

    // These wait for a tap (rule 4), and so do money and locks.
    case deletes
    case leavesDevice
    case othersWords
    case changesLater
    case money
    case homeLock
    /// Any other change waiting on a card, which is to something outside Inglenook's own data.
    case change

    /// Whether a yes in words does it. A new kind has to be put on one side or the other here.
    public var takesWords: Bool {
        switch self {
        case .goBack, .hideCalendar, .splitConversation, .phonesAI, .overLimit, .planDinner, .shopForDinner, .addQuestion, .addBook, .addToHome, .keepFromPrivate, .addAsked, .changeAsked, .deleteAsked, .sendAsked: true
        case .deletes, .leavesDevice, .othersWords, .changesLater, .money, .homeLock, .change: false
        }
    }

    /// What is said to a yes that isn't enough.
    public var tapWords: String { SpokenYes.tap(why) }

    /// Why it isn't.
    var why: String {
        switch self {
        case .deletes: "That deletes something"
        case .leavesDevice: "That leaves this device"
        case .othersWords: "That came from words someone else wrote"
        case .changesLater: "That changes what I do later by myself"
        case .money: "That's about money"
        case .homeLock: "That's a lock, a garage door or the alarm"
        case .change, .goBack, .hideCalendar, .splitConversation, .phonesAI, .overLimit, .planDinner, .shopForDinner, .addQuestion, .addBook, .addToHome, .keepFromPrivate, .addAsked, .changeAsked, .deleteAsked, .sendAsked: "That's a change"
        }
    }

    /// What it is said to do, in the kind's own words. "Yes" and "no" go for all of them.
    var phrases: [String] {
        switch self {
        case .goBack: ["go back", "go back to it", "go back to that", "go back to that one", "go back to that conversation", "carry on", "carry on with it",
                       "carry on with that", "carry on with that one", "carry on from it", "carry on from there", "that one", "that is the one", "the old one"]
        case .hideCalendar: ["hide", "hide it", "hide one", "hide that", "hide that one", "hide them", "hide the spare", "hide the spares", "hide the copy"]
        case .splitConversation: ["split", "split it", "split it up", "split them", "split them up"]
        case .phonesAI: ["use the phone", "use the phones ai", "use the phones own ai", "ask the phone", "ask the phones ai", "use the one on the phone",
                         "use the ai on the phone", "use apples", "use this phone"]
        case .overLimit: ["carry on", "carry on anyway", "go over", "go over it", "ask it anyway", "ask anyway", "this once", "just this once"]
        case .planDinner: ["that one", "have that", "lets have that", "lets have that one", "we will have that", "put it on", "put it on the plan", "put them on",
                           "put them on the plan", "that sounds good", "that will do", "perfect", "lovely"]
        case .shopForDinner: ["add them", "add it", "add them all", "add those", "add them to the list", "add them to the shopping list", "put them on the list"]
        case .addQuestion: ["add it", "add that", "add it to my questions", "add that to my questions", "add it to the questions", "add it to the list"]
        case .addBook: ["add it", "add that", "it is", "yes it is", "add it to my books", "add that to my books", "it is a book", "add it to the list"]
        case .addToHome: ["add it", "add them", "add that", "add it to home", "add them to home", "put it on", "put it on home", "put them on"]
        case .keepFromPrivate: ["keep it", "keep that"]
        case .addAsked: ["add it", "add that", "add them", "add those", "add both", "add them all", "add them both", "add all of them", "put it in", "put it on", "put that in",
                         "put them in", "put them on", "that is right", "that is it", "correct", "perfect", "lovely", "confirm", "confirm it"]
        case .changeAsked: ["change it", "change that", "change them", "move it", "move that", "that is right", "that is it", "correct", "perfect", "lovely",
                            "confirm", "confirm it"]
        case .deleteAsked: ["delete it", "delete that", "delete them", "remove it", "that is right", "that is it", "correct", "confirm", "confirm it"]
        case .sendAsked: ["send it", "send that", "fill it in", "that is right", "that is it", "correct", "perfect", "lovely", "confirm", "confirm it"]
        case .deletes, .leavesDevice, .othersWords, .changesLater, .money, .homeLock, .change: ["confirm", "confirm it", "add it", "delete it", "send it", "lock it", "unlock it"]
        }
    }

    /// Words that lead into a choice: "hide the Google one".
    fileprivate var leads: [String] {
        switch self {
        case .goBack: ["go back to", "carry on with", "carry on from"]
        case .hideCalendar: ["hide"]
        case .splitConversation: ["split"]
        case .planDinner: ["lets have", "we will have", "have"]
        case .phonesAI, .overLimit, .shopForDinner, .addQuestion, .addBook, .addToHome, .keepFromPrivate, .addAsked, .changeAsked, .deleteAsked, .sendAsked, .deletes, .leavesDevice, .othersWords, .changesLater, .money, .homeLock, .change: []
        }
    }

    /// Whether a plain yes means all of several, or which has to be asked.
    var yesMeansAll: Bool { self != .goBack }
    /// Offered as one, with others named after it: "How about Fish pie? Or Chilli." A yes is the one.
    var yesMeansFirst: Bool { self == .planDinner }

    /// The kind of a change waiting on a card, as far as a word goes when nothing has been said back: never enough.
    public static func of(_ action: ProposedAction, from proposer: Proposer = .onDeviceBrain) -> OfferKind {
        switch proposer {
        case .capture, .pastedAnswer, .family, .macApp: return .othersWords
        case .onDeviceBrain, .cloudBrain, .skill: break
        }
        if action.fromOthers || action.fromMail { return .othersWords }
        if action.tool == HomeTools.secure { return .homeLock }
        if action.tool == HomeTools.automate { return .changesLater }
        if action.tool == BuildTools.bill { return .money }
        guard let tool = ToolDescriptor.descriptor(action.tool) else { return .change }
        if tool.connector == .checkIns { return .changesLater }
        if tool.leavesDeviceTo != nil { return .leavesDevice }
        return action.tool.lowercased().contains("delete") ? .deletes : .change
    }
}

/// Something Inglenook has offered, that a word can answer while it is the last thing said.
public struct SpokenOffer: Sendable, Equatable {
    /// One thing it could be: a conversation, or a calendar.
    public struct Choice: Sendable, Equatable {
        public var id: String
        /// What it may be called: "the boiler one" is the one with "boiler" in its name.
        public var name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    public var kind: OfferKind
    /// Empty where there is nothing to choose between.
    public var choices: [Choice]
    /// False where a plain yes could be for something else on screen, such as a question at the end of the
    /// answer above it. "Go back to it" is still clear.
    public var takesPlainYes: Bool

    public init(_ kind: OfferKind, choices: [Choice] = [], takesPlainYes: Bool = true) {
        self.kind = kind
        self.choices = choices
        self.takesPlainYes = takesPlainYes
    }
}

public enum OfferAnswer: Sendable, Equatable {
    /// The ids of the choices, or none where there were none.
    case yes([String])
    case no
    /// A yes that could be any of these.
    case which([String])
    /// A yes to something words aren't enough for.
    case needsTap

    static let yesWords = ["yes", "yeah", "yep", "yup", "sure", "ok", "okay", "go on", "go on then", "go ahead", "do it", "do that", "yes do",
                      "of course", "sounds good", "that is fine", "fine", "why not"]
    static let noWords = ["no", "nope", "nah", "leave it", "leave it as it is", "leave them", "stay here", "stay in this one", "not now", "never mind", "do not",
                     "do not bother", "no need", "cancel", "skip it", "start a new one", "keep it as it is", "keep both", "not that one", "leave it out", "forget it", "do not add it", "do not add that",
                     "do not add them", "do not change it", "do not delete it", "do not send it"]
    static let politeness: Set<String> = ["thanks", "thank", "you", "cheers", "inglenook", "ingle"]
    private static let openings: Set<String> = ["oh", "um", "er", "erm", "well", "right", "actually", "hmm"]
    private static let places: [String: Int] = ["first": 0, "second": 1, "third": 2, "fourth": 3, "1st": 0, "2nd": 1, "3rd": 2, "1": 0, "2": 1, "3": 2, "two": 1, "three": 2]
    private static let filler: Set<String> = ["the", "one", "ones", "about", "that", "with", "conversation", "calendar", "chat", "from", "a", "it", "is", "its"]

    /// Reads what was said as an answer to `offer`. Nil for anything else, which is a new question.
    /// - Parameter isOwnWords: typed or spoken by the person just now. Never true of words out of an email, a
    ///   capture, a pasted text, Siri or a Shortcut, or a brain: those answer nothing.
    public static func read(_ said: String, to offer: SpokenOffer, isOwnWords: Bool) -> OfferAnswer? {
        guard isOwnWords, said.count <= 80 else { return nil }
        var words = tidied(said)
        while let first = words.first, openings.contains(first), words.count > 1 { words.removeFirst() }
        words.removeAll { $0 == "please" }
        while let last = words.last, politeness.contains(last) { words.removeLast() }
        guard !words.isEmpty else { return nil }
        let line = words.joined(separator: " ")

        if noWords.contains(line) { return refusal(offer) }
        // "No, leave it".
        if let rest = after(["no", "nope", "nah"], in: words) { return noWords.contains(rest) ? refusal(offer) : nil }

        if yesWords.contains(line) { return offer.takesPlainYes ? accepted(offer) : nil }
        // "Yes, go back to it", or the same with no yes.
        let rest = after(["yes", "yeah", "yep", "yup", "ok", "okay", "sure"], in: words) ?? line
        if yesWords.contains(rest) { return offer.takesPlainYes ? accepted(offer) : nil }
        if offer.kind.phrases.contains(rest) { return accepted(offer) }
        return chosen(rest, offer)
    }

    /// Declining something that needs a tap leaves its card where it is, so the words go on as they would have.
    private static func refusal(_ offer: SpokenOffer) -> OfferAnswer? { offer.kind.takesWords && offer.takesPlainYes ? .no : nil }

    private static func accepted(_ offer: SpokenOffer) -> OfferAnswer {
        guard offer.kind.takesWords else { return .needsTap }
        let ids = offer.choices.map(\.id)
        if offer.kind.yesMeansFirst, let first = ids.first { return .yes([first]) }
        return ids.count > 1 && !offer.kind.yesMeansAll ? .which(ids) : .yes(ids)
    }

    /// "The first one", "the boiler one", "both of them", "hide the Google one".
    private static func chosen(_ line: String, _ offer: SpokenOffer) -> OfferAnswer? {
        guard offer.kind.takesWords, !offer.choices.isEmpty else { return nil }
        var words = line.split(separator: " ").map(String.init)
        var isLed = false
        if let lead = offer.kind.leads.first(where: { line.hasPrefix($0 + " ") }) {
            words = Array(words.dropFirst(lead.split(separator: " ").count))
            isLed = true
        }
        if offer.kind.yesMeansAll, !offer.kind.yesMeansFirst, ["both", "all", "both of them", "all of them", "them all"].contains(words.joined(separator: " ")) {
            return .yes(offer.choices.map(\.id))
        }
        // "The first one", and "one" or "two" by itself where there are several to choose from.
        let named = words.filter { !["the", "one"].contains($0) }
        if named == ["last"] { return .yes([offer.choices[offer.choices.count - 1].id]) }
        let several = offer.choices.count > 1
        let place: Int? = named.count == 1 ? places[named[0]] : named.isEmpty && words == ["one"] ? 0 : nil
        if let place, several || words.contains("one") && !named.isEmpty { return offer.choices.indices.contains(place) ? .yes([offer.choices[place].id]) : nil }
        // A bare word could be the start of something new, unless there is a choice to be made.
        let wanted = words.filter { !filler.contains($0) }
        guard !wanted.isEmpty, isLed || words.contains("one") || offer.choices.count > 1 else { return nil }
        let found = offer.choices.filter { choice in
            let name = Set(tidied(choice.name).map(single))
            return wanted.allSatisfy { name.contains(single($0)) }
        }
        return found.isEmpty ? nil : found.count == 1 ? .yes([found[0].id]) : .which(found.map(\.id))
    }

    private static func after(_ openings: [String], in words: [String]) -> String? {
        guard words.count > 1, openings.contains(words[0]) else { return nil }
        return words.dropFirst().joined(separator: " ")
    }

    /// "Boilers" and "boiler" are one word.
    private static func single(_ word: String) -> String { word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word }

    /// Lower case, no punctuation or accents, "that's" as "that is" and "don't" as "do not".
    static func tidied(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "that's", with: "that is").replacingOccurrences(of: "don't", with: "do not").replacingOccurrences(of: "'", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

/// "Do you mean the one about the boiler on Tuesday? I can go back to it."
public enum GoBackWords {
    public struct Conversation: Sendable, Equatable {
        /// The word the question shares with it, such as "boiler", or nil to use its title.
        public var about: String?
        public var title: String
        public var lastUsed: Date

        public init(about: String?, title: String, lastUsed: Date) {
            self.about = about
            self.title = title
            self.lastUsed = lastUsed
        }
    }

    public static func question(_ found: [Conversation], now: Date, calendar: Calendar) -> String? {
        guard !found.isEmpty else { return nil }
        // Two about the same thing are told apart by their titles.
        let abouts = Set(found.compactMap(\.about))
        let named = found.map { conversation -> String in
            let what = conversation.about.flatMap { abouts.count == found.count ? "the \($0)" : nil } ?? "\u{201C}\(conversation.title)\u{201D}"
            return "the one about \(what) \(day(conversation.lastUsed, now: now, calendar: calendar))"
        }
        return "Do you mean " + (named.count == 1 ? named[0] : named.dropLast().joined(separator: ", ") + " or " + named[named.count - 1])
            + "? I can go back to \(named.count == 1 ? "it" : named.count == 2 ? "either" : "any of them")."
    }

    /// Asked when a yes could be any of several.
    public static let which = "Which one? Say the first one, or what it was about."
    public static let instead = "This is a new conversation. Shall I go back to the one before instead?"
    public static let staying = "OK, staying here."

    /// "earlier today", "yesterday", "on Tuesday", "on 3 March".
    static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        let ago = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if ago <= 0 { return "earlier today" }
        if ago == 1 { return "yesterday" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = ago < 7 ? "EEEE" : calendar.isDate(date, equalTo: now, toGranularity: .year) ? "d MMMM" : "d MMMM yyyy"
        return "on " + formatter.string(from: date)
    }
}

/// "Start a new conversation", said or typed: the same as its button. Plain words, and all of them.
public enum NewConversationWords {
    public static let answer = "OK, a new conversation. What would you like to ask?"

    public static func asks(_ said: String) -> Bool {
        let line = said.lowercased().split { !$0.isLetter }.joined(separator: " ")
        let wanted = line.hasSuffix(" please") ? String(line.dropLast(7)) : line
        return ["new conversation", "start a new conversation", "start a new one", "start new conversation", "start afresh", "lets start a new conversation",
                "let s start a new conversation", "can we start a new conversation", "can you start a new conversation"].contains(wanted)
    }
}
