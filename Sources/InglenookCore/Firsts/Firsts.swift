import Foundation

// Firsts, and questions to ask (agreed by Michael, 30 Dec 2026): a private place for each child, for the
// parents. Plain code, and it works with no AI. It holds what a parent said and the day, and nothing worked out
// from it: no count beside a name, no age, no average, and no list of what should have happened. Nothing here
// compares one child with another or with anyone else, or says that a child is late.
//
// It is in the vault and nowhere else. No brain is shown it, and it is never on the Board, a widget, a
// notification, the home or an AI app on the Mac. Nothing is learned from it.

/// What a first is about, only so that it can be found again. Never a list to get through.
public enum FirstKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case moving, talking, eating, sleeping, playing, teeth, other

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .moving: "Moving"
        case .talking: "Talking"
        case .eating: "Eating"
        case .sleeping: "Sleeping"
        case .playing: "Playing"
        case .teeth: "Teeth"
        case .other: "Something else"
        }
    }

    /// One kept by a newer version, of a kind this one doesn't have, is something else.
    public init(from decoder: Decoder) throws {
        self = FirstKind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
    }
}

/// Who a question is for.
public enum QuestionFor: String, Codable, Sendable, CaseIterable, Identifiable {
    case healthVisitor, nursery, doctor
    /// Whoever is seen next.
    case anyone

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .healthVisitor: "Health visitor"
        case .nursery: "Nursery"
        case .doctor: "Doctor"
        case .anyone: "Whoever you see next"
        }
    }

    /// "for the health visitor".
    public var phrase: String {
        switch self {
        case .healthVisitor: "the health visitor"
        case .nursery: "the nursery"
        case .doctor: "the doctor"
        case .anyone: "whoever you see next"
        }
    }

    public init(from decoder: Decoder) throws {
        self = QuestionFor(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .anyone
    }
}

/// Something a child did for the first time, or that a parent wants to keep: one line and a day.
public struct ChildFirst: Codable, Sendable, Hashable, Identifiable {
    public static let maxLineLength = 160
    public static let maxWordsLength = 600

    public internal(set) var id: UUID
    /// The child's profile.
    public internal(set) var childID: FamilyProfile.ID
    public internal(set) var line: String
    /// "yyyy-MM-dd", as `MealDay.stamp` writes it.
    public internal(set) var day: String
    public internal(set) var kind: FirstKind
    /// A few words more. Empty for most.
    public internal(set) var words: String
    /// Kept to the parent who wrote it, and never shared with the other.
    public internal(set) var justMe: Bool
    /// It came from the other parent's phone.
    public internal(set) var fromOther: Bool
    /// When it was last changed, in whole seconds, so the later change wins between two phones.
    public internal(set) var at: Date

    init(id: UUID = UUID(), childID: FamilyProfile.ID, line: String, day: String, kind: FirstKind, words: String = "",
         justMe: Bool = false, fromOther: Bool = false, at: Date) {
        self.id = id
        self.childID = childID
        self.line = line
        self.day = day
        self.kind = kind
        self.words = words
        self.justMe = justMe
        self.fromOther = fromOther
        self.at = at
    }

    enum CodingKeys: String, CodingKey { case id, childID, line, day, kind, words, justMe, fromOther, at }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        childID = try c.decode(UUID.self, forKey: .childID)
        line = try c.decode(String.self, forKey: .line)
        day = try c.decode(String.self, forKey: .day)
        kind = try c.decodeIfPresent(FirstKind.self, forKey: .kind) ?? .other
        words = try c.decodeIfPresent(String.self, forKey: .words) ?? ""
        justMe = try c.decodeIfPresent(Bool.self, forKey: .justMe) ?? false
        fromOther = try c.decodeIfPresent(Bool.self, forKey: .fromOther) ?? false
        at = try c.decodeIfPresent(Date.self, forKey: .at) ?? Date(timeIntervalSince1970: 0)
    }
}

/// Something to ask the health visitor, the nursery or the doctor, and what they said.
public struct ChildQuestion: Codable, Sendable, Hashable, Identifiable {
    public static let maxTextLength = 300
    public static let maxAnswerLength = 800

    public internal(set) var id: UUID
    /// Which child it is about, or nil when it doesn't say.
    public internal(set) var childID: FamilyProfile.ID?
    public internal(set) var text: String
    public internal(set) var to: QuestionFor
    public internal(set) var added: Date
    /// The day it was asked, once it has been.
    public internal(set) var askedOn: String?
    public internal(set) var answer: String
    public internal(set) var justMe: Bool
    public internal(set) var fromOther: Bool
    public internal(set) var at: Date

    init(id: UUID = UUID(), childID: FamilyProfile.ID?, text: String, to: QuestionFor, added: Date, askedOn: String? = nil,
         answer: String = "", justMe: Bool = false, fromOther: Bool = false, at: Date) {
        self.id = id
        self.childID = childID
        self.text = text
        self.to = to
        self.added = added
        self.askedOn = askedOn
        self.answer = answer
        self.justMe = justMe
        self.fromOther = fromOther
        self.at = at
    }

    enum CodingKeys: String, CodingKey { case id, childID, text, to, added, askedOn, answer, justMe, fromOther, at }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        childID = try c.decodeIfPresent(UUID.self, forKey: .childID)
        text = try c.decode(String.self, forKey: .text)
        to = try c.decodeIfPresent(QuestionFor.self, forKey: .to) ?? .anyone
        let at = try c.decodeIfPresent(Date.self, forKey: .at) ?? Date(timeIntervalSince1970: 0)
        self.at = at
        added = try c.decodeIfPresent(Date.self, forKey: .added) ?? at
        askedOn = try c.decodeIfPresent(String.self, forKey: .askedOn)
        answer = try c.decodeIfPresent(String.self, forKey: .answer) ?? ""
        justMe = try c.decodeIfPresent(Bool.self, forKey: .justMe) ?? false
        fromOther = try c.decodeIfPresent(Bool.self, forKey: .fromOther) ?? false
    }

    public var isAsked: Bool { askedOn != nil }
}

/// Why a first or a question can't be kept.
public enum FirstsProblem: Error, Equatable, Sendable, LocalizedError {
    case noLine, lineTooLong, wordsTooLong, noChild, badDay, dayToCome, full
    case noQuestion, questionTooLong, answerTooLong, questionsFull, gone

    public var errorDescription: String? {
        switch self {
        case .noLine: "Say what happened."
        case .lineTooLong: "Keep it to one line, up to \(ChildFirst.maxLineLength) letters. There's room for more underneath."
        case .wordsTooLong: "Keep the few words more to \(ChildFirst.maxWordsLength) letters."
        case .noChild: "Choose which child it was."
        case .badDay: "Choose the day it happened."
        case .dayToCome: "That day is still to come."
        case .full: "Inglenook keeps up to \(FirstsBook.mostFirsts) firsts. Delete one first."
        case .noQuestion: "Type the question first."
        case .questionTooLong: "Keep the question to \(ChildQuestion.maxTextLength) letters."
        case .answerTooLong: "Keep the answer to \(ChildQuestion.maxAnswerLength) letters."
        case .questionsFull: "Inglenook keeps up to \(FirstsBook.mostQuestions) questions. Delete one first."
        case .gone: "That has been deleted."
        }
    }
}

/// The firsts and the questions, in the vault. Empty on a fresh install.
public struct FirstsBook: Codable, Sendable, Equatable {
    public static let mostFirsts = 2_000
    public static let mostQuestions = 300

    public internal(set) var firsts: [ChildFirst]
    public internal(set) var questions: [ChildQuestion]
    /// The cards on home answered Not now, each by who or which child and the day it was for. Never a word of
    /// what is kept, and each goes once its day has passed.
    private(set) var putAway: Set<String>
    /// What someone else marked Just me, kept for them and shown to nobody else (`JustMeAside.swift`).
    var others: [FirstsAside]

    public init() {
        firsts = []
        questions = []
        putAway = []
        others = []
    }

    public static let empty = FirstsBook()

    enum CodingKeys: String, CodingKey { case firsts, questions, putAway, others }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One this version can't read is dropped, and the rest are kept (`VaultLoss` keeps the file).
        firsts = ((try? c.decodeIfPresent([Lenient<ChildFirst>].self, forKey: .firsts)) ?? []).compactMap(\.value)
        questions = ((try? c.decodeIfPresent([Lenient<ChildQuestion>].self, forKey: .questions)) ?? []).compactMap(\.value)
        putAway = (try? c.decodeIfPresent(Set<String>.self, forKey: .putAway)) ?? []
        others = ((try? c.decodeIfPresent([Lenient<FirstsAside>].self, forKey: .others)) ?? []).compactMap(\.value)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(firsts, forKey: .firsts)
        try c.encode(questions, forKey: .questions)
        try c.encode(putAway.sorted(), forKey: .putAway)
        if !others.isEmpty { try c.encode(others, forKey: .others) }
    }

    public var isEmpty: Bool { firsts.isEmpty && questions.isEmpty }

    // MARK: Reading

    public func first(_ id: ChildFirst.ID) -> ChildFirst? { firsts.first { $0.id == id } }
    public func question(_ id: ChildQuestion.ID) -> ChildQuestion? { questions.first { $0.id == id } }

    /// One child's, the latest first. Never two children's together.
    public func firsts(of child: FamilyProfile.ID) -> [ChildFirst] {
        firsts.filter { $0.childID == child }.sorted { ($0.day, $0.at, $0.id.uuidString) > ($1.day, $1.at, $1.id.uuidString) }
    }

    /// Those still to ask, the oldest first. For one person, with what is for whoever is seen next.
    public func waiting(for who: QuestionFor? = nil) -> [ChildQuestion] {
        questions.filter { !$0.isAsked && (who == nil || who == .anyone || $0.to == who || $0.to == .anyone) }
            .sorted { ($0.added, $0.id.uuidString) < ($1.added, $1.id.uuidString) }
    }

    /// Those asked, the latest first.
    public var asked: [ChildQuestion] {
        questions.filter(\.isAsked).sorted { ($0.askedOn ?? "", $0.at, $0.id.uuidString) > ($1.askedOn ?? "", $1.at, $1.id.uuidString) }
    }

    /// Children something is kept about who aren't in People now.
    public func childrenLeftBehind(profiles: ProfileBook) -> [FamilyProfile.ID] {
        var seen = Set<FamilyProfile.ID>()
        return firsts.map(\.childID).filter { profiles.profile($0) == nil && seen.insert($0).inserted }
    }

    // MARK: Firsts

    /// Keeps one. The same line for the same child and day is the one already here, so words said twice, or asked
    /// again in another conversation, don't make two.
    @discardableResult
    public mutating func add(_ line: String, words: String = "", on day: String, kind: FirstKind? = nil, for child: FamilyProfile.ID?,
                             justMe: Bool = false, now: Date, calendar: Calendar) throws -> ChildFirst {
        guard let child else { throw FirstsProblem.noChild }
        let line = try Self.checked(line: line), words = try Self.checked(words: words)
        try Self.check(day: day, now: now, calendar: calendar)
        if let same = firsts.first(where: { $0.childID == child && $0.day == day && ProfileText.folded($0.line) == ProfileText.folded(line) }) { return same }
        guard firsts.count < Self.mostFirsts else { throw FirstsProblem.full }
        let first = ChildFirst(childID: child, line: line, day: day, kind: kind ?? FirstsWords.kind(of: line), words: words, justMe: justMe,
                               at: AimBook.whole(now))
        firsts.append(first)
        return first
    }

    public mutating func change(_ id: ChildFirst.ID, line: String, words: String, on day: String, kind: FirstKind, for child: FamilyProfile.ID?,
                                justMe: Bool, now: Date, calendar: Calendar) throws {
        guard let index = firsts.firstIndex(where: { $0.id == id }) else { throw FirstsProblem.gone }
        guard let child else { throw FirstsProblem.noChild }
        var first = firsts[index]
        first.line = try Self.checked(line: line)
        first.words = try Self.checked(words: words)
        try Self.check(day: day, now: now, calendar: calendar)
        first.day = day
        first.kind = kind
        first.childID = child
        // Only the parent who wrote it may keep it to themselves: the other already has it.
        first.justMe = first.fromOther ? false : justMe
        guard first != firsts[index] else { return }
        first.at = AimBook.after(firsts[index].at, now)
        firsts[index] = first
    }

    public mutating func delete(_ id: ChildFirst.ID) { firsts.removeAll { $0.id == id } }

    /// Everything kept about one child.
    public mutating func forget(child: FamilyProfile.ID) {
        firsts.removeAll { $0.childID == child }
        questions.removeAll { $0.childID == child }
    }

    // MARK: Questions

    @discardableResult
    public mutating func ask(_ text: String, to who: QuestionFor, about child: FamilyProfile.ID? = nil, justMe: Bool = false,
                             now: Date) throws -> ChildQuestion {
        let text = try Self.checked(question: text)
        if let same = questions.first(where: { !$0.isAsked && $0.childID == child && $0.to == who && ProfileText.folded($0.text) == ProfileText.folded(text) }) {
            return same
        }
        guard questions.count < Self.mostQuestions else { throw FirstsProblem.questionsFull }
        let at = AimBook.whole(now)
        let question = ChildQuestion(childID: child, text: text, to: who, added: at, justMe: justMe, at: at)
        questions.append(question)
        return question
    }

    public mutating func change(_ id: ChildQuestion.ID, text: String, to who: QuestionFor, about child: FamilyProfile.ID?, answer: String,
                                justMe: Bool, now: Date) throws {
        let text = try Self.checked(question: text)
        guard answer.count <= ChildQuestion.maxAnswerLength else { throw FirstsProblem.answerTooLong }
        try edit(id, now: now) { question in
            question.text = text
            question.to = who
            question.childID = child
            question.answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            question.justMe = question.fromOther ? false : justMe
        }
    }

    /// Ticked once it has been asked, or put back. What they said stays either way.
    public mutating func tick(_ id: ChildQuestion.ID, asked: Bool, now: Date, calendar: Calendar) {
        try? edit(id, now: now) { $0.askedOn = asked ? MealDay.stamp(now, calendar: calendar) : nil }
    }

    public mutating func delete(question id: ChildQuestion.ID) { questions.removeAll { $0.id == id } }

    private mutating func edit(_ id: ChildQuestion.ID, now: Date, _ change: (inout ChildQuestion) -> Void) throws {
        guard let index = questions.firstIndex(where: { $0.id == id }) else { throw FirstsProblem.gone }
        var question = questions[index]
        change(&question)
        guard question != questions[index] else { return }
        question.at = AimBook.after(questions[index].at, now)
        questions[index] = question
    }

    // MARK: Not now

    /// Puts a card on home away, by its key, for that day only.
    public mutating func dismiss(card key: String, now: Date, calendar: Calendar) {
        let today = MealDay.stamp(now, calendar: calendar)
        putAway = putAway.filter { String($0.suffix(10)) >= today }
        putAway.insert(key)
    }

    func isPutAway(_ key: String) -> Bool { putAway.contains(key) }

    /// What a copy for another device carries: all of it but what was put away here.
    var forAnotherDevice: FirstsBook {
        var copy = self
        copy.putAway = []
        return copy
    }

    // MARK: Checks

    private static func checked(line: String) throws -> String {
        let line = ProfileText.oneLine(line)
        guard line.contains(where: { $0.isLetter || $0.isNumber }) else { throw FirstsProblem.noLine }
        guard line.count <= ChildFirst.maxLineLength else { throw FirstsProblem.lineTooLong }
        return line
    }

    private static func checked(words: String) throws -> String {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.count <= ChildFirst.maxWordsLength else { throw FirstsProblem.wordsTooLong }
        return words
    }

    private static func checked(question: String) throws -> String {
        let text = ProfileText.oneLine(question)
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { throw FirstsProblem.noQuestion }
        guard text.count <= ChildQuestion.maxTextLength else { throw FirstsProblem.questionTooLong }
        return text
    }

    private static func check(day: String, now: Date, calendar: Calendar) throws {
        guard MealDay.date(day, calendar: calendar) != nil else { throw FirstsProblem.badDay }
        guard day <= MealDay.stamp(now, calendar: calendar) else { throw FirstsProblem.dayToCome }
    }
}

// MARK: A look back

/// Something from about this time in an earlier year.
public struct FirstsLookBack: Sendable, Hashable, Identifiable {
    /// 1 is a year ago.
    public let years: Int
    public let first: ChildFirst

    public var id: UUID { first.id }
    /// "A year ago", "3 years ago".
    public var when: String { years == 1 ? "A year ago" : "\(years) years ago" }
}

extension FirstsBook {
    /// How far each side of the same day in an earlier year still counts as this time of year.
    static let lookBackDays = 21
    static let furthestBack = 25

    /// One child's from about this time in earlier years, the nearest year first. Only ever shown when someone
    /// taps for it, or on the birthday.
    public func lookBack(at child: FamilyProfile.ID, now: Date, calendar: Calendar) -> [FirstsLookBack] {
        let theirs = firsts(of: child), today = calendar.startOfDay(for: now)
        var seen = Set<ChildFirst.ID>()
        return (1...Self.furthestBack).flatMap { years -> [FirstsLookBack] in
            guard let then = calendar.date(byAdding: .year, value: -years, to: today),
                  let from = calendar.date(byAdding: .day, value: -Self.lookBackDays, to: then),
                  let to = calendar.date(byAdding: .day, value: Self.lookBackDays, to: then) else { return [] }
            let first = MealDay.stamp(from, calendar: calendar), last = MealDay.stamp(to, calendar: calendar)
            return theirs.filter { $0.day >= first && $0.day <= last && seen.insert($0.id).inserted }
                .map { FirstsLookBack(years: years, first: $0) }
        }
    }

    /// A child with something to look back at whose birthday is today, from the birthdays typed in Gift ideas and
    /// the calendar's, read live. Profiles hold no birth day, so without one of those nothing is said.
    /// - Parameter hasSomething: whether there is something to look back at, where a child's stories count too.
    public func birthday(among children: [FamilyProfile], gifts: GiftBook, calendarBirthdays: [CalendarBirthday], now: Date,
                         calendar: Calendar, hasSomething: ((FamilyProfile) -> Bool)? = nil) -> FamilyProfile? {
        let today = calendar.startOfDay(for: now)
        let named = calendarBirthdays.filter { calendar.isDate($0.date, inSameDayAs: today) }.compactMap(\.personName).map(ProfileText.folded)
        func isToday(_ child: FamilyProfile) -> Bool {
            if gifts.people.contains(where: { $0.profileID == child.id && $0.birthday?.next(after: today, calendar: calendar) == today }) { return true }
            return ([child.name] + child.alsoCalled).contains { named.contains(ProfileText.folded($0)) }
        }
        return children.first { child in
            guard isToday(child), !isPutAway(Self.birthdayKey(child.id, now: now, calendar: calendar)) else { return false }
            return hasSomething?(child) ?? !lookBack(at: child.id, now: now, calendar: calendar).isEmpty
        }
    }

    public static func birthdayKey(_ child: FamilyProfile.ID, now: Date, calendar: Calendar) -> String {
        "birthday|\(child.uuidString)|\(MealDay.stamp(now, calendar: calendar))"
    }
}

// MARK: Before an appointment

/// An appointment in the calendar with questions waiting for it: "Health visitor on Thursday: 3 questions".
/// Worked out from the calendar each time, and nothing of the event is kept.
public struct QuestionVisit: Sendable, Hashable, Identifiable {
    public let who: QuestionFor
    public let day: String
    public let questions: [ChildQuestion]
    public let line: String

    /// What Not now is kept under: who and the day, never the event.
    public var id: String { "ask|\(who.rawValue)|\(day)" }
}

extension FirstsBook {
    /// How many days before it the card shows.
    static let visitDaysAhead = 3

    /// The next appointment there are questions for, from today to three days off.
    /// - Parameter children: each child's name by profile, so a question about one isn't shown for another's visit.
    public func visit(in events: [FamilyEvent], children: [FamilyProfile], now: Date, calendar: Calendar) -> QuestionVisit? {
        let today = calendar.startOfDay(for: now)
        guard questions.contains(where: { !$0.isAsked }),
              let end = calendar.date(byAdding: .day, value: Self.visitDaysAhead + 1, to: today) else { return nil }
        let names = Dictionary(children.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        for event in events.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            guard event.takesTime, event.end > now, event.start < end, let who = Self.who(event.title) else { continue }
            let title = " " + DistressCheck.normalise(event.title) + " "
            let titled = names.values.filter { title.contains(" " + DistressCheck.normalise($0) + " ") }
            let here = Set(event.people).intersection(names.values).union(titled)
            // A grown-up's own appointment with the doctor.
            if who == .doctor, here.isEmpty, !event.people.isEmpty { continue }
            let theirs = waiting(for: who).filter { question in
                guard let child = question.childID, let name = names[child], !here.isEmpty else { return true }
                return here.contains(name)
            }
            let day = max(event.start, today)
            let count = theirs.count == 1 ? "1 question" : "\(theirs.count) questions"
            let name = DiaryAnswer.dayName(day, now: now, calendar: calendar)
            let visit = QuestionVisit(who: who, day: MealDay.stamp(day, calendar: calendar), questions: theirs,
                                      line: "\(who.label) \(["today", "tomorrow"].contains(name) ? name : "on " + name): \(count)")
            if !theirs.isEmpty, !isPutAway(visit.id) { return visit }
        }
        return nil
    }

    private static let healthVisitor = ["health visitor", "health visitors", "health visiting", "hv", "baby clinic", "development review", "developmental review",
                                        "one year review", "1 year review", "two year review", "2 year review"]
    private static let doctor = ["doctor", "doctors", "dr", "gp", "paediatrician", "paediatrics", "nurse", "midwife"]
    private static let nursery = ["nursery", "preschool", "pre school", "childminder"]
    /// An ordinary day at nursery isn't a time to ask: a meeting there is.
    private static let meetings = ["meeting", "parents", "review", "key worker", "key person", "chat", "open", "evening", "catch up", "settling"]

    /// Who an event is with, from its title. Nil for anything else.
    static func who(_ title: String) -> QuestionFor? {
        let words = " " + DistressCheck.normalise(title) + " "
        func has(_ any: [String]) -> Bool { any.contains { words.contains(" " + $0 + " ") } }
        if has(healthVisitor) { return .healthVisitor }
        if has(nursery) { return has(meetings) ? .nursery : nil }
        return has(doctor) ? .doctor : nil
    }
}
