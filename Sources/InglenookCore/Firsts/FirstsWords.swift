import Foundation

/// What is said and printed. Plain facts a parent gave, and never a judgement, a count or a comparison.
public enum FirstsWords {
    /// "Sunday 3 January 2027".
    public static func day(_ stamp: String, calendar: Calendar) -> String {
        guard let date = MealDay.date(stamp, calendar: calendar) else { return stamp }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM yyyy"
        return formatter.string(from: date)
    }

    /// "today", "yesterday", or "Sunday 3 January 2027".
    static func when(_ stamp: String, now: Date, calendar: Calendar) -> String {
        if stamp == MealDay.stamp(now, calendar: calendar) { return "today" }
        if let before = calendar.date(byAdding: .day, value: -1, to: now), stamp == MealDay.stamp(before, calendar: calendar) { return "yesterday" }
        return day(stamp, calendar: calendar)
    }

    /// Ends with one full stop, whatever it ended with.
    static func sentence(_ text: String) -> String {
        let text = ProfileText.oneLine(text)
        guard let last = text.last else { return text }
        return ".!?".contains(last) ? text : text + "."
    }

    static let stays = "No AI is shown it."

    public static func kept(_ first: ChildFirst, name: String, now: Date, calendar: Calendar) -> String {
        "Kept in \(Possessive.of(name)) firsts, for \(when(first.day, now: now, calendar: calendar)): \(sentence(first.line)) \(stays)"
    }

    /// Read out: without the part about where it stays, which is on the screen.
    public static func keptAloud(_ first: ChildFirst, name: String, now: Date, calendar: Calendar) -> String {
        "Kept in \(Possessive.of(name)) firsts, for \(when(first.day, now: now, calendar: calendar))."
    }

    public static func added(_ question: ChildQuestion) -> String {
        "Added to your questions for \(question.to.phrase): \(sentence(question.text)) \(stays)"
    }

    public static func addedAloud(_ question: ChildQuestion) -> String { "Added to your questions for \(question.to.phrase)." }

    /// "Read me my questions".
    public static func read(_ questions: [ChildQuestion], for who: QuestionFor?, name: (FamilyProfile.ID) -> String?) -> String {
        let whose = who.map { $0 == .anyone ? "" : " for \($0.phrase)" } ?? ""
        guard !questions.isEmpty else { return "You have no questions waiting\(whose)." }
        let count = questions.count == 1 ? "One question" : "\(questions.count) questions"
        let lines = questions.map { question -> String in
            // Said only where the question doesn't say it itself.
            guard let child = question.childID.flatMap(name), question.text.range(of: child, options: [.caseInsensitive, .diacriticInsensitive]) == nil else {
                return sentence(question.text)
            }
            return "About \(child): \(sentence(question.text))"
        }
        return count + whose + ".\n" + lines.joined(separator: "\n")
    }

    /// "A year ago: Took her first steps. Sunday 3 January 2027."
    public static func lookBack(_ found: [FirstsLookBack], name: String, calendar: Calendar, most: Int = 3) -> String {
        guard !found.isEmpty else { return "Nothing is kept from about this time in an earlier year for \(name). Everything you have kept is on the screen, in Firsts." }
        return found.prefix(most).map { "\($0.when): \(sentence($0.first.line)) \(day($0.first.day, calendar: calendar))." }.joined(separator: "\n")
    }

    public static func found(_ firsts: [ChildFirst], name: String, calendar: Calendar, most: Int = 3) -> String {
        guard !firsts.isEmpty else { return "Nothing you've kept for \(name) has those words in it. Everything you have kept is in Firsts." }
        return firsts.prefix(most).map { "\(day($0.day, calendar: calendar)): \(sentence($0.line))" }.joined(separator: "\n")
    }

    // MARK: "Is this normal?"

    /// Said whatever the question, and the same each time. It gives no opinion, and says who can.
    public static let cannotJudge = "I can't judge that, and I won't guess. Your health visitor or GP can, and NHS 111 is there at any time, by phone or online. If it's an emergency, call 999."
    /// The same, with 999 first, when the words sound as if something is happening now.
    public static let cannotJudgeUrgent = "If this is happening now, or you're worried it's an emergency, call 999. I can't judge it, and I won't guess. NHS 111 is there at any time, and your health visitor or GP can help."
    public static let offersToAdd = " Shall I add it to your questions to ask?"
    /// Under the questions, on every screen that has them.
    public static let notUrgent = "Not for anything urgent. Call 999 in an emergency, or NHS 111 at any time."

    public static let handedOver = "Those words were pasted, or came from Siri or a Shortcut, so I haven't kept them, and nothing was sent. If they're yours, tap the button and I will."
    public static let whichChild = "Which child was it? Choose on the screen, and I'll keep it. Nothing was sent."
    public static let noChildYet = "I don't know that child yet. Add them in Settings, People and invites, as a child, and I can keep their firsts. Nothing was sent."

    // MARK: Paper

    /// One child's firsts as plain text, to print or to share by the person's own tap. The screen leaves out
    /// those kept to one parent (`mayLeave`).
    public static func paper(_ firsts: [ChildFirst], name: String, calendar: Calendar) -> String {
        // The oldest first, as a book reads.
        let lines = firsts.sorted { ($0.day, $0.at) < ($1.day, $1.at) }.map { first -> String in
            [day(first.day, calendar: calendar), first.line, first.words].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        return ([name] + lines).joined(separator: "\n\n")
    }

    /// The questions as plain text, with what was said to those asked.
    public static func paper(_ questions: [ChildQuestion], name: (FamilyProfile.ID) -> String?) -> String {
        let lines = questions.map { question -> String in
            let about = question.childID.flatMap(name).map { "About \($0)" }
            let answer = question.answer.isEmpty ? nil : "Answer: " + question.answer
            return [question.to.label, about, question.text, answer].compactMap { $0 }.joined(separator: "\n")
        }
        return (["Questions to ask"] + lines).joined(separator: "\n\n")
    }

    /// What may go on paper or in the share sheet: nothing marked Just me.
    public static func mayLeave(_ firsts: [ChildFirst]) -> [ChildFirst] { firsts.filter { !$0.justMe } }
    public static func mayLeave(_ questions: [ChildQuestion]) -> [ChildQuestion] { questions.filter { !$0.justMe } }

    // MARK: Finding

    private static let kinds: [(FirstKind, Set<String>)] = [
        (.teeth, ["tooth", "teeth", "dentist", "toothbrush"]),
        (.sleeping, ["slept", "sleep", "nap", "napped", "night", "cot", "bed", "bedtime"]),
        (.eating, ["ate", "eat", "eating", "food", "spoon", "fork", "cup", "drank", "bottle", "solids", "solid", "tasted", "porridge", "banana"]),
        (.talking, ["word", "words", "said", "says", "talk", "talked", "talking", "sentence", "sang", "sing", "counted"]),
        (.moving, ["step", "steps", "walk", "walked", "walking", "crawl", "crawled", "crawling", "roll", "rolled", "sat", "stood", "ran", "jumped", "climbed",
                   "bike", "swam", "swimming", "swim", "danced", "hopped", "kicked", "scooter", "rode"]),
        (.playing, ["played", "play", "drew", "painted", "drawing", "tower", "puzzle", "game", "book", "seek", "built", "clapped", "waved", "friend"])
    ]

    /// The kind a line is likely about, to start from. The parent can change it.
    static func kind(of line: String) -> FirstKind {
        let words = Set(DistressCheck.normalise(line).split(separator: " ").map(String.init))
        return kinds.first { !$0.1.isDisjoint(with: words) }?.0 ?? .other
    }

    /// Words that mean the same when looking: "When did she walk?" finds "Took her first steps".
    private static let same: [Set<String>] = [
        ["walk", "walked", "walking", "step", "steps"], ["talk", "talked", "talking", "word", "words", "said", "say", "speak", "spoke"],
        ["crawl", "crawled", "crawling"], ["tooth", "teeth"], ["sleep", "slept", "sleeping"], ["eat", "ate", "eating", "eaten", "food", "try", "tried", "taste", "tasted"],
        ["roll", "rolled", "rolling"], ["sit", "sat", "sitting"], ["stand", "stood", "standing"], ["swim", "swam", "swimming"],
        ["laugh", "laughed", "giggle", "giggled"], ["smile", "smiled"], ["ride", "rode", "bike"], ["clap", "clapped"], ["wave", "waved"], ["run", "ran"], ["draw", "drew"]
    ]
    private static let small: Set<String> = ["the", "a", "an", "her", "his", "their", "my", "our", "first", "firsts", "time", "for", "on", "in", "at", "to", "and", "of", "with",
                                             "she", "he", "they", "did", "do", "start", "started", "was", "had", "have", "take", "took", "get", "got", "lose", "lost", "when", "what", "up", "over"]

    static func subject(_ text: String) -> [Set<String>] {
        DistressCheck.normalise(text).split(separator: " ").map(String.init).filter { !small.contains($0) }
            .map { word in same.first { $0.contains(word) } ?? [word] }
    }
}

extension FirstsBook {
    /// One child's, by the words typed in the search box and by kind. Each word typed may be the start of one.
    public func search(_ text: String, kind: FirstKind? = nil, of child: FamilyProfile.ID) -> [ChildFirst] {
        let wanted = DistressCheck.normalise(text).split(separator: " ").map(String.init)
        return firsts(of: child).filter { first in
            guard kind == nil || first.kind == kind else { return false }
            let words = DistressCheck.normalise(first.line + " " + first.words).split(separator: " ").map(String.init)
            return wanted.allSatisfy { part in words.contains { $0.hasPrefix(part) } }
        }
    }

    /// The ones a question asks about: "When did Ottilie take her first steps?" Every word that says something has
    /// to be there, as itself or as one that means the same.
    public func find(_ question: String, of child: FamilyProfile.ID) -> [ChildFirst] {
        let wanted = FirstsWords.subject(question)
        guard !wanted.isEmpty else { return [] }
        return firsts(of: child).filter { first in
            let words = Set(DistressCheck.normalise(first.line + " " + first.words).split(separator: " ").map(String.init))
            return wanted.allSatisfy { !$0.isDisjoint(with: words) }
        }
    }
}
