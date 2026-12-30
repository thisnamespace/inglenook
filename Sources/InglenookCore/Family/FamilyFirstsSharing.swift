import Foundation

// Firsts and questions between the two parents' phones (agreed by Michael, 30 Dec 2026). Off until each switches
// it on, behind Family itself, and sealed as everything of the family's is. Each first and each question is one
// record, so two added on different phones at once are both kept, and the later change to one wins.
//
// What stays on the phone it was written on: anything marked Just me, anything about a child who isn't linked to
// the family, every question for the doctor, and any words the gate reads as a health detail, since Apple limits
// health information in iCloud (`FamilyShareGate`).
//
// Each sync, the app shares what changed here since the last one (`shareFirsts`), syncs, and takes in what the
// other phone changed (`receiveFirsts`), as it does for family aims.

/// What travels: a first, or a question with its answer.
public enum SharedFirsts: Codable, Sendable, Hashable {
    case first(SharedFirst)
    case question(SharedQuestion)

    static let prefix = "first."

    var recordName: String {
        switch self {
        case .first(let first): Self.prefix + "kept." + first.id.uuidString
        case .question(let question): Self.prefix + "asked." + question.id.uuidString
        }
    }

    var at: Date {
        switch self {
        case .first(let first): first.at
        case .question(let question): question.at
        }
    }

    func validate() throws {
        switch self {
        case .first(let first): try first.validate()
        case .question(let question): try question.validate()
        }
    }
}

/// A first as it is shared. It has no field to say one is Just me, since one that is never travels.
public struct SharedFirst: Codable, Sendable, Hashable {
    public var id: UUID
    public var childID: UUID
    public var line: String
    public var day: String
    public var kind: FirstKind
    public var words: String
    public var at: Date

    func validate() throws {
        try FamilyLimits.text(line, max: ChildFirst.maxLineLength, what: "First")
        guard words.count <= ChildFirst.maxWordsLength else { throw FamilyModelError.invalid("The words with a first are too long") }
        try FamilyLimits.day(day)
    }
}

public struct SharedQuestion: Codable, Sendable, Hashable {
    public var id: UUID
    public var childID: UUID?
    public var text: String
    public var to: QuestionFor
    public var added: Date
    public var askedOn: String?
    public var answer: String
    public var at: Date

    func validate() throws {
        try FamilyLimits.text(text, max: ChildQuestion.maxTextLength, what: "Question")
        guard answer.count <= ChildQuestion.maxAnswerLength else { throw FamilyModelError.invalid("An answer is too long") }
        if let askedOn { try FamilyLimits.day(askedOn) }
    }
}

extension FamilyAimPeople {
    /// Everything here that may be shared, by record name.
    func items(of book: FirstsBook) -> [String: SharedFirsts] {
        let kept = book.firsts.compactMap { first -> SharedFirsts? in
            guard !first.justMe, let child = members[first.childID] else { return nil }
            return .first(SharedFirst(id: first.id, childID: child, line: first.line, day: first.day, kind: first.kind, words: first.words, at: first.at))
        }
        let asked = book.questions.compactMap { question -> SharedFirsts? in
            guard !question.justMe else { return nil }
            var child: UUID?
            if let here = question.childID {
                guard let member = members[here] else { return nil }
                child = member
            }
            return .question(SharedQuestion(id: question.id, childID: child, text: question.text, to: question.to, added: question.added,
                                            askedOn: question.askedOn, answer: question.answer, at: question.at))
        }
        return Dictionary((kept + asked).map { ($0.recordName, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

extension FamilyReplica {
    /// What the family has of them, by record name.
    var firsts: [String: SharedFirsts] {
        entries.filter { $0.key.hasPrefix(SharedFirsts.prefix) }.compactMapValues { entry in
            if case .firsts(let shared)? = entry.record.item { return shared }
            return nil
        }
    }

    var firstsTakenBack: Set<String> {
        Set(entries.filter { $0.key.hasPrefix(SharedFirsts.prefix) && $0.value.record.deleted }.keys)
    }
}

extension FamilyState {
    /// Before a sync: shares what changed on this phone since the last one. Nothing while it is off. One deleted
    /// here, or marked Just me since it was shared, is taken back from the other phone. A change the gate refuses,
    /// such as an answer with a health detail in it, stays here, and the other phone keeps what it has.
    public mutating func shareFirsts(_ book: FirstsBook, people: FamilyAimPeople, now: Date = Date()) {
        guard sharing.firsts, var replica, replica.phase == .member else { return }
        let mine = people.items(of: book), known = firstsKnown ?? [], theirs = replica.firsts
        for (name, item) in mine.sorted(by: { $0.key < $1.key }) {
            if let held = theirs[name] {
                guard item.at > held.at else { continue }
            } else if known.contains(name), replica.takenBackByAnother(name) {
                continue
            }
            try? replica.share(.firsts(item), choices: sharing, now: now)
        }
        // By what is in the book, and not by what may be shared: a child taken out of People here isn't a reason to
        // take anything from the other parent.
        let stays = Set(book.recordNames(leavingOutJustMe: true))
        for (name, held) in theirs.sorted(by: { $0.key < $1.key }) where known.contains(name) && !stays.contains(name) {
            try? replica.unshare(.firsts(held), now: now)
        }
        self.replica = replica
    }

    /// After a sync: takes in what the other phone changed.
    /// - Parameter snapshot: the book as `shareFirsts` read it. One deleted here since then isn't put back, and goes
    ///   at the next sync.
    public mutating func receiveFirsts(into book: inout FirstsBook, sharedFrom snapshot: FirstsBook, people: FamilyAimPeople) {
        guard sharing.firsts, let replica, replica.phase == .member else { return }
        let before = Set(snapshot.recordNames()), here = Set(book.recordNames()), known = firstsKnown ?? []
        for name in replica.firstsTakenBack where known.contains(name) && replica.takenBackByAnother(name) { book.drop(recordNamed: name) }
        var next: Set<String> = []
        for (name, held) in replica.firsts.sorted(by: { $0.key < $1.key }) {
            // About a child who isn't linked here: it waits, and isn't known, so nothing takes it back for being missing.
            guard book.take(held, people: people, mayAdd: !(before.contains(name) && !here.contains(name))) else { continue }
            next.insert(name)
        }
        firstsKnown = next
    }

    /// Switches it on or off on this phone. Off keeps what the family already has, and shares nothing more.
    public mutating func setSharingFirsts(_ on: Bool) {
        sharing.firsts = on
        firstsKnown = nil
    }
}

extension FirstsBook {
    fileprivate func recordNames(leavingOutJustMe: Bool = false) -> [String] {
        let kept = firsts.filter { !leavingOutJustMe || !$0.justMe }.map { SharedFirsts.prefix + "kept." + $0.id.uuidString }
        let asked = questions.filter { !leavingOutJustMe || !$0.justMe }.map { SharedFirsts.prefix + "asked." + $0.id.uuidString }
        return kept + asked
    }

    fileprivate mutating func drop(recordNamed name: String) {
        firsts.removeAll { SharedFirsts.prefix + "kept." + $0.id.uuidString == name && !$0.justMe }
        questions.removeAll { SharedFirsts.prefix + "asked." + $0.id.uuidString == name && !$0.justMe }
    }

    /// Takes one in, unless what is here is newer or is Just me. Returns whether this phone now knows of it.
    fileprivate mutating func take(_ shared: SharedFirsts, people: FamilyAimPeople, mayAdd: Bool) -> Bool {
        switch shared {
        case .first(let theirs):
            guard let child = people.profiles[theirs.childID] else { return false }
            let index = firsts.firstIndex { $0.id == theirs.id }
            // Marked Just me here while the sync was out: it goes from the other phone at the next one.
            if let index, firsts[index].at > theirs.at || firsts[index].justMe { return true }
            guard index != nil || mayAdd else { return true }
            let first = ChildFirst(id: theirs.id, childID: child, line: theirs.line, day: theirs.day, kind: theirs.kind, words: theirs.words,
                                   fromOther: index.map { firsts[$0].fromOther } ?? true, at: theirs.at)
            if let index { firsts[index] = first } else { firsts.append(first) }
        case .question(let theirs):
            var child: FamilyProfile.ID?
            if let member = theirs.childID {
                guard let known = people.profiles[member] else { return false }
                child = known
            }
            let index = questions.firstIndex { $0.id == theirs.id }
            if let index, questions[index].at > theirs.at || questions[index].justMe { return true }
            guard index != nil || mayAdd else { return true }
            // An answer that stayed here for its health details isn't lost to a tick made there.
            let answer = theirs.answer.isEmpty ? index.map { questions[$0].answer } ?? "" : theirs.answer
            let question = ChildQuestion(id: theirs.id, childID: child, text: theirs.text, to: theirs.to, added: theirs.added, askedOn: theirs.askedOn,
                                         answer: answer, fromOther: index.map { questions[$0].fromOther } ?? true, at: theirs.at)
            if let index { questions[index] = question } else { questions.append(question) }
        }
        return true
    }
}
