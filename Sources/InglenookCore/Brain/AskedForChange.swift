import Foundation

// Whether the person's own words ask for something to be changed, remembered or done every week (31 Dec 2026). A small
// model offers events, facts and routines beside the answer to a plain question. Plain code reads the words, and what
// nobody asked for is left out before it can wait for a tap. It only ever takes away: whatever stays goes through
// `ActionValidator` as it always did (rule 4).

public enum AskedForChange {
    public enum Reading: Sendable, Equatable, CaseIterable {
        /// "Add dentist Friday at 9", "Can you move swimming to Tuesday?"
        case change
        /// "Yes please" or "The second one", to something just asked or offered.
        case reply
        /// "Swimming Tuesday 5pm for Ella", "Ella hates peas": a change may come of it, if it is about the same thing.
        case telling
        /// A question, or a greeting. Nothing may come of it but an answer.
        case nothing
    }

    /// The answer before this, which these words may follow.
    public struct Before: Sendable, Equatable {
        public var reply: String
        /// It offered a change, or made one.
        public var proposed: Bool

        public init(reply: String = "", proposed: Bool = false) {
            self.reply = reply
            self.proposed = proposed
        }

        var asked: Bool { reply.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?") }
    }

    /// Past this many letters it is something pasted or poured out, where one question mark doesn't make a question.
    static let longest = 200

    public static func read(_ said: String, after before: Before = Before()) -> Reading {
        let words = OfferAnswer.tidied(said)
        guard !words.isEmpty else { return .nothing }
        if clauses(of: said).contains(where: asks) { return .change }
        if isQuestion(said) { return before.proposed && words.contains("instead") ? .reply : .nothing }
        if words.allSatisfy({ greetings.contains($0) }) { return .nothing }
        return before.asked || before.proposed ? .reply : .telling
    }

    /// Whether the brain is told of the changes it may propose. A question that asks for none is answered in words.
    public static func mayPropose(_ said: String, after before: Before = Before()) -> Bool {
        read(said, after: before) != .nothing || asksForRoutine(said, after: before)
    }

    /// A question about photos, which the brain has to look for before it can answer.
    public static func looksForPhotos(_ said: String) -> Bool {
        !Set(OfferAnswer.tidied(said)).isDisjoint(with: ["photo", "photos", "picture", "pictures", "screenshot", "screenshots", "image", "images", "snap", "snaps", "selfie", "selfies"])
    }

    // MARK: What stays

    /// The answer with only what the words asked for, and how many things were left out.
    public static func sorted(_ reply: BrainReply, for said: String, after before: Before = Before()) -> (reply: BrainReply, leftOut: Int) {
        let reading = read(said, after: before)
        let words = OfferAnswer.tidied(said), own = subject(words)
        func isKept(_ text: String) -> Bool {
            switch reading {
            case .change: !remembering.isDisjoint(with: words)
            case .reply: isAbout(text, own) || !remembering.isDisjoint(with: OfferAnswer.tidied(before.reply))
            case .telling: isAbout(text, own)
            case .nothing: false
            }
        }
        var left = reply
        left.actions = reply.actions.filter { action in
            // One Inglenook doesn't have is refused by name, unless nothing was asked for.
            guard let tool = ToolDescriptor.descriptor(action.tool) else { return reading != .nothing }
            // Looking something up changes nothing.
            if tool.effect == .read { return true }
            if tool.id == MemoryItem.saveTool { return isKept(action.arguments["text"] ?? "") }
            switch reading {
            case .change, .reply: return true
            case .nothing: return false
            case .telling:
                let text = action.arguments.filter { !unsaid.contains($0.key) && !$0.key.hasSuffix("ID") && !$0.key.hasSuffix("IDs") }.values.joined(separator: " ")
                // "Swimming is cancelled": the change names only the event.
                return isAbout(text, own) || (text.isEmpty && !happened.isDisjoint(with: words))
            }
        }
        left.memories = reply.memories.filter(isKept)
        if !asksForRoutine(said, after: before) { left.skills = [] }
        if reading == .nothing { left.unreadActions = 0 }
        let leftOut = reply.actions.count - left.actions.count + reply.memories.count - left.memories.count
            + reply.skills.count - left.skills.count + reply.unreadActions - left.unreadActions
        return (left, leftOut)
    }

    /// The answer as it goes on: with only what was asked for, and no word of a change where every one was left out.
    /// Nothing is said of what was left out, since nobody asked for it.
    public static func kept(_ reply: BrainReply, for said: String, after before: Before = Before()) -> BrainReply {
        let found = sorted(reply, for: said, after: before)
        var left = found.reply
        if found.leftOut > 0, !left.proposesSomething { left.reply = withoutClaims(left.reply) }
        return left
    }

    // MARK: What it says

    public static let nothingChanged = "I haven't changed anything."

    /// The words of an answer whose changes were all left out, without a sentence that says one was made.
    public static func withoutClaims(_ reply: String) -> String {
        let all = sentences(reply)
        let kept = all.filter { $0.range(of: claim, options: .regularExpression) == nil }
        guard kept.count < all.count else { return reply }
        guard !kept.isEmpty else { return nothingChanged + " To add something, say so, such as \u{201C}Add dentist Friday at 9\u{201D}." }
        return kept.joined(separator: " ") + " " + nothingChanged
    }

    private static let claim = #"(?i)\b(?:i['\u2019]ve|i have|i['\u2019]ll|i will|i['\u2019]m|i am)\b[^.!?]{0,20}\b(?:add|added|adding|put|putting|book|booked|booking|set|setting|creat(?:e|ed|ing)|schedul(?:e|ed|ing)|mov(?:e|ed|ing)|chang(?:e|ed|ing)|updat(?:e|ed|ing)|delet(?:e|ed|ing)|remov(?:e|ed|ing)|cancel|cancelled|remember|remembered|noted?|sav(?:e|ed|ing)|propos(?:e|ed|ing))\b|^\s*(?:added|adding|created|saved|noted)\b"#

    private static func sentences(_ text: String) -> [String] {
        var rest = Substring(text), found: [String] = []
        while let gap = rest.range(of: #"(?<=[.!?])\s+|\n+"#, options: .regularExpression) {
            found.append(String(rest[..<gap.lowerBound]))
            rest = rest[gap.upperBound...]
        }
        found.append(String(rest))
        return found.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    // MARK: Asking for a change

    /// What may stand before an instruction without being part of it.
    private static let openers: Set<String> = ["ok", "okay", "so", "hey", "hi", "hello", "right", "well", "oh", "um", "er", "inglenook", "ingle", "yes", "yeah", "yep", "no",
                                               "nope", "actually", "great", "thanks", "lovely", "perfect", "good", "lets"]
    private static let fillers: Set<String> = ["please", "also", "just", "quickly", "maybe", "possibly", "kindly", "now", "then"]
    private static let greetings: Set<String> = ["thanks", "thank", "you", "hello", "hi", "hey", "good", "morning", "afternoon", "evening", "night", "bye", "goodbye", "cheers",
                                                 "inglenook", "ingle", "no", "nope", "nah", "very", "much"]
    /// These are only ever something to do.
    private static let instructions: Set<String> = [
        "add", "schedule", "remind", "create", "delete", "remove", "cancel", "rename", "reschedule", "postpone", "invite", "put", "pencil", "pop", "stick", "tick", "untick",
        "arrange", "organise", "organize", "fix", "insert", "replace", "clear", "send", "save", "dim", "unlock", "bring", "tidy"
    ]
    /// These may be a thing as well: "Book club on Friday", "Plan for Saturday?", "the text from Gran".
    private static let either: Set<String> = [
        "move", "change", "book", "plan", "note", "mark", "set", "text", "email", "message", "update", "log", "swap", "shift", "push", "sort", "switch", "turn", "lock", "play",
        "pause", "record", "share", "order", "draft", "write", "tell", "ask", "remember"
    ]
    /// These ask for a change only with something to make or keep: "Can you make a note", never "Can you make sense of it".
    private static let weak: Set<String> = ["make", "get", "give", "have", "start", "run", "keep", "build"]
    private static let ours: Set<String> = [
        "event", "events", "reminder", "reminders", "appointment", "calendar", "diary", "list", "note", "chore", "chores", "bill", "profile", "collection", "alarm", "routine",
        "skill", "shortcut", "message", "email"
    ]
    private static let determiners: Set<String> = ["the", "a", "an", "my", "our", "his", "her", "their", "this", "that", "these", "those", "it", "them", "some", "another", "all", "both"]
    /// After one of these, a word that may be a thing is one.
    private static let makesAThing: Set<String> = ["for", "from", "on", "in", "at", "of", "with", "about", "by", "is", "was", "to", "club", "fair", "shop", "week", "day", "date",
                                                   "group", "token", "menu", "form", "list", "message", "messages", "today", "tomorrow", "tonight"]
    private static let asking: Set<String> = ["what", "whats", "when", "whens", "where", "wheres", "who", "whos", "why", "which", "how", "is", "are", "am", "do", "does", "did",
                                              "was", "were", "should", "shall", "have", "has", "had", "any"]
    private static let questionWords: Set<String> = ["what", "whats", "when", "whens", "where", "wheres", "who", "whos", "why", "which", "how"]
    private static let modals: Set<String> = ["can", "could", "will", "would", "cant", "couldnt", "wont", "wouldnt"]
    /// "Can I add football?" asks for it. "Can I cancel the dentist by phone?" asks about it.
    private static let mine: Set<String> = ["add", "put", "set", "schedule", "create"]
    private static let doing: Set<String> = ["adding", "moving", "booking", "putting", "changing", "cancelling", "deleting", "removing", "scheduling", "setting", "reminding"]
    private static let remembering: Set<String> = ["remember", "note", "save", "keep", "record", "forget", "memory"]
    private static let happened: Set<String> = ["cancelled", "canceled", "moved", "postponed", "rescheduled", "changed", "paid", "sorted", "finished", "done", "booked", "bought"]
    /// Parts of a change that say nothing of what it is about.
    private static let unsaid: Set<String> = ["start", "end", "due", "day", "repeats", "repeatsUntil", "field", "kind", "stage", "slot", "person", "stars", "times", "serves", "born"]

    private static func isQuestion(_ said: String) -> Bool {
        guard said.count > longest else { return SpokenYes.readsAsQuestion(said) }
        let line = said.trimmingCharacters(in: .whitespacesAndNewlines)
        return line.hasSuffix("?") || SpokenYes.readsAsQuestion(line.replacingOccurrences(of: "?", with: " "))
    }

    /// "What's on Friday, and add dentist at 9" as its two parts, without what only leads into each.
    private static func clauses(of said: String) -> [Clause] {
        said.split { ".!?,;:\n".contains($0) }.flatMap { part -> [Clause] in
            let parts: [[String]] = OfferAnswer.tidied(String(part)).split { $0 == "and" || $0 == "but" }.map { words in
                Array(words.filter { !fillers.contains($0) }.drop { openers.contains($0) })
            }
            let isAsked = said.contains("?") && (parts.first?.first.map(asking.contains) ?? false)
            return parts.enumerated().map { place, words in Clause(words: words, isStillAsking: isAsked && place > 0) }
        }
    }

    private struct Clause {
        var words: [String]
        /// "What did I buy and put away?": the second part is asked as well.
        var isStillAsking: Bool
    }

    private static func asks(_ clause: Clause) -> Bool {
        let words = clause.words
        guard let first = words.first else { return false }
        let line = words.joined(separator: " ")
        if line.range(of: #"^(?:do not|never) (?:let (?:me|us) )?forget\b"#, options: .regularExpression) != nil { return true }
        if line.range(of: #"\b(?:can|could|may) (?:i|we) (?:have|get) (?:a|another) reminder\b"#, options: .regularExpression) != nil { return true }
        let isAsking = asking.contains(first) && !(first == "do" && words.dropFirst().first.map(determiners.contains) == true)
        if !isAsking, line.range(of: #"\b(?:need|want|like) (?:an?|another) (?:reminder|event|appointment)\b"#, options: .regularExpression) != nil { return true }
        return words.indices.contains { (place: Int) -> Bool in
            // "I don't want to add anything" asks for nothing.
            guard !words[..<place].contains("not"), !words[..<place].contains("never") else { return false }
            let verb = words[place]
            let next: String? = place + 1 < words.count ? words[place + 1] : nil
            let before: String? = place > 0 ? words[place - 1] : nil
            let lead: String? = place > 1 ? words[place - 2] : nil
            guard let before else { return !clause.isStillAsking && isInstruction(verb, next, words, place, isSure: false) }
            if doing.contains(verb) { return ["mind", "about"].contains(before) }
            guard let lead, questionWords.isDisjoint(with: words[..<place]) else { return false }
            let isOffered: Bool = switch before {
            case "you", "we", "someone", "inglenook", "ingle": modals.contains(lead)
            case "can", "could", "would", "will": ["you", "we"].contains(lead)
            case "i": modals.contains(lead) && mine.contains(verb)
            case "me", "us": lead == "help"
            case "to": isAsking ? ["possible", "able"].contains(lead) : ["want", "like", "need", "love", "wanted", "have", "got", "remember", "possible", "able", "you"].contains(lead)
            default: false
            }
            return isOffered && isInstruction(verb, next, words, place, isSure: true)
        }
    }

    /// - Parameter isSure: the words before it leave no doubt that it is something to do.
    private static func isInstruction(_ verb: String, _ next: String?, _ words: [String], _ place: Int, isSure: Bool) -> Bool {
        switch verb {
        case "remember":
            // "Can you remember what I said about the boiler?" is a question.
            return next.map { !questionWords.union(["if", "whether", "the", "me", "my", "our", "last"]).contains($0) } ?? false
        case "tell", "ask":
            return next.map { !["me", "us", "you", "about"].contains($0) } ?? false
        case "send", "bring", "text", "email", "message", "write":
            // "Can you send me the address?"
            if next == "me" || next == "us" { return false }
        case "let":
            return next != nil && next != "me" && next != "us" && words[place...].contains("know")
        case "make":
            if next == "it" || next == "sure" { return true }
        default: break
        }
        if instructions.contains(verb) { return true }
        if weak.contains(verb) { return !ours.isDisjoint(with: words[place...]) }
        guard either.contains(verb) else { return false }
        guard let next else { return isSure }
        return isSure || determiners.contains(next) || !makesAThing.contains(next)
    }

    // MARK: Asking for a routine

    private static let days = "(?:mon|tues|wednes|thurs|fri|satur|sun)days?"
    private static let often = "(?:\\b(?:every|each) (?:\\w+ )?(?:day|morning|afternoon|evening|night|week|weekday|weekend|\(days))\\b|\\b(?:daily|weekly|routines?|skills?|regularly|from now on)\\b|\\bon (?:mon|tues|wednes|thurs|fri|satur|sun)days\\b)"

    /// "Every Sunday, tell me the week ahead". Not "What's on every Monday?", and not an event that repeats.
    public static func asksForRoutine(_ said: String, after before: Before = Before()) -> Bool {
        let words = Array(OfferAnswer.tidied(said).filter { !fillers.contains($0) }.drop { openers.contains($0) })
        guard let first = words.first else { return false }
        func isOften(_ words: [String]) -> Bool { words.joined(separator: " ").range(of: often, options: .regularExpression) != nil }
        guard isOften(words) else { return read(said, after: before) == .reply && isOften(OfferAnswer.tidied(before.reply)) }
        if asking.contains(first) { return false }
        if said.contains("?"), !(modals.contains(first) && words.dropFirst().first == "you") { return false }
        let isNamed = !Set(words).isDisjoint(with: ["routine", "routines", "skill", "skills"])
        return isNamed || Set(words).isDisjoint(with: ["add", "schedule", "book", "put"])
    }

    // MARK: What it is about

    private static let common: Set<String> = [
        "the", "and", "for", "with", "from", "that", "this", "have", "has", "our", "your", "add", "new", "event", "reminder", "are", "was", "will", "can", "you", "she", "his", "her",
        "him", "they", "them", "what", "when", "where", "who", "not", "but", "all", "got", "get", "had", "its", "ive", "there", "then", "about", "today", "tomorrow", "tonight", "week",
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "day", "time"
    ]

    private static func subject(_ words: [String]) -> Set<String> { Set(words.filter { $0.count > 2 && !common.contains($0) && !$0.allSatisfy(\.isNumber) }) }

    /// Whether some text has a word the person used, or one that starts the same: "swims" and "swimming" by "swim".
    private static func isAbout(_ text: String, _ own: Set<String>) -> Bool {
        subject(OfferAnswer.tidied(text)).contains { word in
            own.contains { mine in
                if mine == word { return true }
                let short = mine.count < word.count ? mine : word, long = mine.count < word.count ? word : mine
                return short.count >= 4 && long.hasPrefix(short) || short.count > 4 && short.hasSuffix("s") && long.hasPrefix(short.dropLast())
            }
        }
    }
}

/// An answer that is word for word the one before it, to a different question: a small model copies its own last words.
public enum SameAnswer {
    public static let note = "That's the same answer as before. If it doesn't fit, try asking it another way."
    /// Shorter than this it may well be right twice: "Yes, at nine."
    static let shortest = 20

    public static func isRepeat(_ reply: String, to question: String, after history: [ConversationTurn]) -> Bool {
        guard reply.count >= shortest, let answered = history.last, answered.role == .assistant,
              let asked = history.last(where: { $0.role == .user }) else { return false }
        return plain(answered.text) == plain(reply) && plain(asked.text) != plain(question)
    }

    private static func plain(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}
