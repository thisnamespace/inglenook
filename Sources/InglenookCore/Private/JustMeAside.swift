import Foundation

// Just me, and whose it is (30 Dec 2026). What is marked Just me in the firsts and the stories belongs to the person whose
// device this is. When the vault becomes someone else's, by a copy opened on their device or by "You are" in Settings, People and invites,
// it is put aside with who wrote it: kept whole, and read by no screen, answer, search, print or share. It comes back for the
// person who wrote it. A copy made before that was noted doesn't say who, so What Inglenook knows asks.

/// The firsts and questions one person kept to themselves.
public struct FirstsAside: Codable, Sendable, Equatable {
    /// Whose they are. Nil when a copy didn't say.
    var writer: FamilyProfile.ID?
    var book: FirstsBook
}

/// The stories and moments one person kept to themselves.
public struct StoriesAside: Codable, Sendable, Equatable {
    /// Whose they are. Nil when a copy didn't say.
    var writer: FamilyProfile.ID?
    var book: StoryBook
}

/// Someone whose Just me things are kept here, out of sight.
public struct JustMeAside: Sendable, Hashable, Identifiable {
    public let person: FamilyProfile.ID?
    /// Nil when nobody in People is known to have written them.
    public let name: String?

    public var id: String { person?.uuidString ?? "" }

    public var words: String {
        guard let name else { return "Some firsts or stories here are marked Only me, and nothing says who wrote them. They're out of sight until you say." }
        return "\(name) marked some firsts or stories Only me. They're kept, and out of sight here."
    }
}

extension FirstsBook {
    /// The book as this person sees it, without what is kept aside for others.
    public var withoutOthers: FirstsBook {
        var copy = self
        copy.others = []
        return copy
    }

    /// Every first and question here goes. What is kept aside for someone else is theirs, and stays.
    public mutating func deleteAll() {
        let kept = others
        self = FirstsBook()
        others = kept
    }

    mutating func putAside(for writer: FamilyProfile.ID?) {
        var mine = FirstsBook()
        mine.firsts = firsts.filter { $0.justMe }
        mine.questions = questions.filter { $0.justMe }
        guard !mine.isEmpty else { return }
        firsts.removeAll { $0.justMe }
        questions.removeAll { $0.justMe }
        if let index = others.firstIndex(where: { $0.writer == writer }) {
            others[index].book.take(mine)
        } else {
            others.append(FirstsAside(writer: writer, book: mine))
        }
    }

    mutating func bringBack(where isTheirs: (FamilyProfile.ID?) -> Bool) {
        let back = others.filter { isTheirs($0.writer) }
        others.removeAll { isTheirs($0.writer) }
        for one in back { take(one.book) }
    }

    private mutating func take(_ other: FirstsBook) {
        let kept = Set(other.firsts.map { $0.id }), asked = Set(other.questions.map { $0.id })
        firsts.removeAll { kept.contains($0.id) }
        questions.removeAll { asked.contains($0.id) }
        firsts += other.firsts
        questions += other.questions
    }
}

extension StoryBook {
    /// The book as this person sees it, without what is kept aside for others.
    public var withoutOthers: StoryBook {
        var copy = self
        copy.others = []
        return copy
    }

    /// Every story here goes. What is kept aside for someone else is theirs, and stays.
    public mutating func deleteAll() {
        for story in stories { leaveWithOthers(story) }
        let kept = others
        self = StoryBook()
        others = kept
    }

    /// A story about to go from here stays with anyone who kept a moment in it to themselves, as theirs alone.
    mutating func leaveWithOthers(_ story: FamilyStory) {
        var theirs = story
        theirs.justMe = true
        theirs.fromOther = false
        for index in others.indices {
            let book = others[index].book
            guard book.moments.contains(where: { $0.storyID == story.id }), book.story(story.id) == nil else { continue }
            others[index].book.stories.append(theirs)
        }
    }

    /// A Just me story goes with all of its moments.
    mutating func putAside(for writer: FamilyProfile.ID?) {
        var mine = StoryBook()
        mine.stories = stories.filter { $0.justMe }
        let whole = Set(mine.stories.map { $0.id })
        mine.moments = moments.filter { $0.justMe || whole.contains($0.storyID) }
        guard !mine.stories.isEmpty || !mine.moments.isEmpty else { return }
        stories.removeAll { $0.justMe }
        moments.removeAll { $0.justMe || whole.contains($0.storyID) }
        if let index = others.firstIndex(where: { $0.writer == writer }) {
            others[index].book.take(mine)
        } else {
            others.append(StoriesAside(writer: writer, book: mine))
        }
    }

    mutating func bringBack(where isTheirs: (FamilyProfile.ID?) -> Bool) {
        let back = others.filter { isTheirs($0.writer) }
        others.removeAll { isTheirs($0.writer) }
        for one in back { take(one.book) }
    }

    private mutating func take(_ other: StoryBook) {
        let here = Set(stories.map { $0.id })
        stories += other.stories.filter { !here.contains($0.id) }
        // Into a story that isn't Just me, each of them is Just me by itself.
        let open = Set(stories.filter { !$0.justMe }.map { $0.id })
        let coming = other.moments.map { moment -> StoryMoment in
            guard open.contains(moment.storyID) else { return moment }
            var kept = moment
            kept.justMe = true
            return kept
        }
        let ids = Set(coming.map { $0.id })
        moments.removeAll { ids.contains($0.id) }
        moments += coming
    }
}

extension Vault {
    /// Puts the firsts back changed. What a story took from one that is now Just me is Just me too.
    public mutating func setFirsts(_ book: FirstsBook, now: Date) {
        firsts = book
        let kept = Set(book.firsts.filter { $0.justMe }.map { "first|" + $0.id.uuidString })
        guard !kept.isEmpty else { return }
        for moment in stories.moments where !moment.justMe {
            guard let source = moment.source, kept.contains(source) else { continue }
            try? stories.edit(moment: moment.id, now: now) { $0.justMe = true }
        }
    }

    /// Whose Just me things are kept here out of sight, in the order of People, and last those nobody is known to have written.
    public var justMeAside: [JustMeAside] {
        let writers = firsts.others.map { $0.writer } + stories.others.map { $0.writer }
        let known = Set(writers.compactMap { $0 }.filter { profiles.profile($0) != nil })
        var found = profiles.people.filter { known.contains($0.id) }.map { JustMeAside(person: $0.id, name: $0.name) }
        if writers.contains(where: { isNobodys($0) }) { found.append(JustMeAside(person: nil, name: nil)) }
        return found
    }

    private func isNobodys(_ writer: FamilyProfile.ID?) -> Bool {
        guard let writer else { return true }
        return profiles.profile(writer) == nil
    }

    /// "They're mine", for those nobody is known to have written.
    public mutating func claimJustMe() {
        let people = Set(profiles.people.map { $0.id })
        let isNobodys = { (writer: FamilyProfile.ID?) -> Bool in
            guard let writer else { return true }
            return !people.contains(writer)
        }
        firsts.bringBack(where: isNobodys)
        stories.bringBack(where: isNobodys)
    }

    public mutating func deleteJustMeAside() {
        firsts.others = []
        stories.others = []
    }

    mutating func putJustMeAside(for writer: FamilyProfile.ID?) {
        firsts.putAside(for: writer)
        stories.putAside(for: writer)
    }

    /// After a change to People: with your own profile deleted nobody is you, and what you marked Just me is kept aside.
    public mutating func settleDeletedOwner() {
        guard let owner = profiles.owner, profiles.profile(owner) == nil else { return }
        putJustMeAside(for: owner)
        profiles.owner = nil
    }

    /// Undo for a deleted profile. If it is yours, what you marked Just me is back with it.
    public mutating func restoreProfile(_ removed: ProfileBook.Removed) {
        profiles.restore(removed)
        if profiles.owner == removed.profile.id { bringBackJustMe(of: removed.profile.id) }
    }

    /// Whether something this person marked Just me is kept here out of sight, for them.
    public func keepsAside(for person: FamilyProfile.ID) -> Bool { justMeAside.contains { $0.person == person } }

    mutating func bringBackJustMe(of person: FamilyProfile.ID) {
        firsts.bringBack { $0 == person }
        stories.bringBack { $0 == person }
    }
}
