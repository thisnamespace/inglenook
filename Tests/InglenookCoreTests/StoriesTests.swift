import Foundation
import Testing
@testable import InglenookCore

/// Stories (asked for by Michael, 30 Dec 2026). Invented family: Sam and Robin, with Ella and Percy, and Gran, who
/// visits (rule 7).
@Suite("Stories")
struct StoriesTests {
    static let calendar = StickersTests.london
    /// Friday 15 January 2027.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let today = "2027-01-15"

    static let sam = FamilyProfile(name: "Sam"), robin = FamilyProfile(name: "Robin")
    static let ella = FamilyProfile(name: "Ella", stage: .child, birthMonth: 7, birthYear: 2025)
    static let percy = FamilyProfile(name: "Percy", stage: .child)
    static let profiles = ProfileBook(people: [sam, robin, ella, percy], owner: sam.id)

    static func book(_ title: String = "Ella's story", of people: [UUID] = [ella.id], isFamily: Bool = false) throws -> (book: StoryBook, id: UUID) {
        var book = StoryBook.empty
        let story = try book.start(title, of: people, isFamily: isFamily, profiles: profiles, now: now)
        return (book, story.id)
    }

    @discardableResult
    static func add(_ words: String, on when: String = today, by name: String = "", quiet: Bool = false, justMe: Bool = false, picture: StoryPicture? = nil,
                    to id: UUID, in book: inout StoryBook) throws -> StoryMoment {
        let draft = StoryMoment.Draft(when: when, words: words, saidBy: name, picture: picture, isQuiet: quiet, justMe: justMe)
        return try book.add(draft, to: id, now: now, calendar: calendar)
    }

    static func read(_ text: String, book: StoryBook = .empty, follows: Bool = false, people: [FamilyProfile] = profiles.people) -> StoriesAsk? {
        StoriesAsk.read(text, people: people, owner: sam.id, visitors: ["Gran", "Auntie Ottilie"], book: book, follows: follows, now: now, calendar: calendar)
    }

    static func said(_ text: String, book: StoryBook = .empty) -> StoryDraft? {
        if case .add(let draft)? = read(text, book: book) { return draft }
        return nil
    }

    static func words(_ parts: [StoryBook.Part]) -> [String] { parts.flatMap { $0.moments.map(StoryWords.line) } }

    // MARK: Whose it may be

    @Test func aChildOrYouAndNeverAnotherAdult() throws {
        #expect(StoryRules.whoItMayBeOf(Self.profiles).map(\.name) == ["Sam", "Ella", "Percy"])
        var book = StoryBook.empty
        #expect(throws: StoryProblem.anotherAdult) { try book.start("Robin's story", of: [Self.robin.id], profiles: Self.profiles, now: Self.now) }
        #expect(throws: StoryProblem.anotherAdult) { try book.start("Two of us", of: [Self.ella.id, Self.robin.id], profiles: Self.profiles, now: Self.now) }
        // Someone who visits has no profile, so can't have one.
        #expect(throws: StoryProblem.noOne) { try book.start("Gran's story", of: [UUID()], profiles: Self.profiles, now: Self.now) }
        #expect(throws: StoryProblem.noOne) { try book.start("Nobody", of: [], profiles: Self.profiles, now: Self.now) }
        #expect(book.stories.isEmpty)
        let ideas = book.ideas(from: StoryHoldings(profiles: Self.profiles), now: Self.now, calendar: Self.calendar, most: 20)
        #expect(ideas.map(\.title) == ["Ella's story", "Percy's story", "Our story", "Sam's story"])
        #expect(ideas.allSatisfy { !$0.people.contains(Self.robin.id) })
    }

    @Test func aChildsIsBothParentsAndTheRestStartAsYours() throws {
        let child = try Self.book().book, mine = try Self.book("My years", of: [Self.sam.id]).book
        let pair = try Self.book("Ella and me", of: [Self.ella.id, Self.sam.id]).book, family = try Self.book("Our story", of: [], isFamily: true).book
        #expect(!child.stories[0].justMe && mine.stories[0].justMe && pair.stories[0].justMe && family.stories[0].justMe)
        // One another adult shared of themselves can be read and not changed.
        let theirs = FamilyStory(title: "Robin's story", people: [Self.robin.id], fromOther: true, at: Self.now)
        #expect(!StoryRules.mayChange(theirs, profiles: Self.profiles))
        let shared = FamilyStory(title: "Ella's story", people: [Self.ella.id], fromOther: true, at: Self.now)
        #expect(StoryRules.mayChange(shared, profiles: Self.profiles))
    }

    // MARK: Moments

    @Test func aMomentIsADayAMonthOrAYear() throws {
        var (book, id) = try Self.book()
        try Self.add("Sang to the ducks", on: "2026-07-14", to: id, in: &book)
        try Self.add("Liked the lift", on: "2026", to: id, in: &book)
        try Self.add("Found a crab", on: "2026-07", to: id, in: &book)
        #expect(Self.words(book.parts(of: id)) == ["Liked the lift", "Found a crab", "Sang to the ducks"])
        let said = book.parts(of: id)[0].moments.map { StoryWords.when($0.when, calendar: Self.calendar) }
        #expect(said == ["2026", "July 2026", "Tuesday 14 July 2026"])
        for bad in ["2026-7", "yesterday", "2026-13", "2026-02-30", ""] {
            #expect(throws: StoryProblem.badWhen, "\(bad)") { try Self.add("Words", on: bad, to: id, in: &book) }
        }
        for early in ["2028", "2027-02", "2027-01-16"] {
            #expect(throws: StoryProblem.stillToCome, "\(early)") { try Self.add("Words", on: early, to: id, in: &book) }
        }
        #expect(StoryWhen.of(Self.now, .month, calendar: Self.calendar) == "2027-01")
    }

    @Test func wordsAreKeptAsTheyWereSaidAndNothingIsAdded() throws {
        var (book, id) = try Self.book()
        let words = "she sang to the ducks\nand they sang back!"
        let moment = try Self.add(words, by: "Gran", to: id, in: &book)
        #expect(moment.words == words && moment.kind == .said)
        #expect(StoryWords.aloud(moment, calendar: Self.calendar) == "Friday 15 January 2027. Gran said: she sang to the ducks. and they sang back!")
        // With nobody's words, the day and the picture and no more.
        let picture = StoryPicture(.photos, id: "A1/L0/001")
        let silent = try Self.add("", on: "2026-07-14", picture: picture, to: id, in: &book)
        #expect(silent.words.isEmpty && silent.title.isEmpty && silent.saidBy.isEmpty && silent.liked.isEmpty)
        #expect(StoryWords.aloud(silent, calendar: Self.calendar) == "Tuesday 14 July 2026.")
        #expect(throws: StoryProblem.nothingInIt) { try Self.add(" ", to: id, in: &book) }
        // Words that name who said them aren't given the name twice.
        let named = try Self.add("Gran said the sea was colder", on: "2026-08-01", by: "Gran", to: id, in: &book)
        #expect(StoryWords.by(named) == nil && StoryWords.by(moment) == "Gran said it")
    }

    @Test func takingOutRewordingAndMoving() throws {
        var (book, id) = try Self.book()
        let ducks = try Self.add("Sang to the ducks", on: "2026-05-01", to: id, in: &book)
        let crab = try Self.add("Found a crab", on: "2026-06-01", to: id, in: &book)
        let again = try Self.add("sang to the ducks", on: "2026-05-01", to: id, in: &book)
        #expect(again.id == ducks.id && book.moments.count == 2, "Said twice, it is one")
        book.move(crab.id, by: -1, now: Self.now)
        #expect(Self.words(book.parts(of: id)) == ["Found a crab", "Sang to the ducks"])
        // One added after they were put in an order goes before the first that is later than it.
        try Self.add("Fell in a puddle", on: "2026-04-01", to: id, in: &book)
        #expect(Self.words(book.parts(of: id)) == ["Fell in a puddle", "Found a crab", "Sang to the ducks"])
        try book.reword(ducks.id, "Sang to the swans", now: Self.now, calendar: Self.calendar)
        let changed = try #require(book.moment(ducks.id))
        #expect(changed.words == "Sang to the swans" && changed.at > ducks.at)
        book.takeOut(crab.id)
        #expect(Self.words(book.parts(of: id)) == ["Fell in a puddle", "Sang to the swans"])
    }

    @Test func chaptersAreNamedMovedAndTakenAway() throws {
        var (book, id) = try Self.book()
        let sea = try book.addChapter("By the sea", to: id, now: Self.now), home = try book.addChapter("At home", to: id, now: Self.now)
        let same = try book.addChapter("by the sea", to: id, now: Self.now)
        #expect(same.id == sea.id)
        var draft = StoryMoment.Draft(when: "2026-07", words: "Found a crab", chapterID: sea.id)
        try book.add(draft, to: id, now: Self.now, calendar: Self.calendar)
        draft.words = "Hid in the cupboard"
        draft.chapterID = home.id
        try book.add(draft, to: id, now: Self.now, calendar: Self.calendar)
        book.moveChapter(home.id, in: id, by: -1, now: Self.now)
        try book.rename(sea.id, in: id, to: "Our week by the sea", now: Self.now)
        #expect(book.parts(of: id).map(\.name) == ["At home", "Our week by the sea"])
        book.removeChapter(home.id, from: id, now: Self.now)
        #expect(book.parts(of: id).map(\.name) == ["Our week by the sea", ""], "Its moment stays")
        #expect(throws: StoryProblem.noChapterName) { try book.addChapter(" ", to: id, now: Self.now) }
    }

    @Test(arguments: ["Weighed 9 kg today", "She is 80 cm tall", "He's on the 50th centile", "Temperature of 38", "Ate 400 calories"])
    func aHealthFigureIsLeftOut(words: String) throws {
        var (book, id) = try Self.book()
        #expect(throws: StoryProblem.healthFigure) { try Self.add(words, to: id, in: &book) }
    }

    @Test func anOrdinaryNumberIsntAHealthFigure() throws {
        var (book, id) = try Self.book()
        for words in ["Counted to 10", "Caught a 2 pound fish", "Stood as tall as she could", "Ran the 100 metres"] { try Self.add(words, to: id, in: &book) }
        #expect(book.moments.count == 4)
    }

    // MARK: Gathered from what is held

    static func held() throws -> StoryHoldings {
        var firsts = FirstsBook.empty
        for (line, day) in [("Swam a width", "2026-09-01"), ("Swam without armbands", "2026-10-01"), ("Laughed at the dog", "2026-03-01")] {
            try firsts.add(line, on: day, for: ella.id, now: now, calendar: calendar)
        }
        try firsts.add("Swam a length", on: "2026-09-02", for: percy.id, now: now, calendar: calendar)
        var outings = OutingBook.empty
        outings.set(Outing(place: OutingPlace(name: "Riverside Farm", kind: .farm), day: "2026-07-04", who: [sam.id, ella.id, percy.id],
                           ratings: [ella.id: .loved, percy.id: .notForMe]))
        outings.set(Outing(place: OutingPlace(name: "Hilltop Castle", kind: .castle), day: "2026-08-04", who: [sam.id, ella.id]))
        outings.set(Outing(place: OutingPlace(name: "Soft play", kind: .softPlay), day: "2027-01-20", who: [ella.id]))
        let gran = Visitor(name: "Gran", kind: .grandparent)
        let visitors = VisitorBook(people: [gran], visits: [Visit(visitorID: gran.id, day: "2026-10-05", lastDay: "2026-10-08"), Visit(visitorID: gran.id, day: "2027-02-01")])
        let gifts = GiftBook(people: [GiftPerson(name: "Ella", profileID: ella.id, birthday: GiftBirthday(day: 14, month: 7))])
        return StoryHoldings(firsts: firsts, outings: outings, visitors: visitors, gifts: gifts, profiles: profiles)
    }

    @Test func aChapterIsSuggestedAndOneTapKeepsIt() throws {
        var (book, id) = try Self.book()
        let held = try Self.held()
        let found = book.suggestions(for: id, from: held, now: Self.now, calendar: Self.calendar)
        #expect(found.map(\.line) == ["Days out in 2026, 2 moments", "Learning to swim, 2 moments", "2026, 3 moments"])
        #expect(book.moments.isEmpty, "Nothing is kept until it is tapped")
        let farm = try #require(found[0].moments.first)
        // Only what the child it is about said of it, and never beside another child's.
        #expect(farm.title == "Riverside Farm" && farm.liked == "Ella loved it." && farm.words.isEmpty)

        let swim = found[1]
        let kept = try book.keep(swim, in: id, now: Self.now)
        #expect(book.parts(of: id).map(\.name) == ["Learning to swim"] && Self.words(book.parts(of: id)) == ["Swam a width", "Swam without armbands"])
        #expect(book.suggestions(for: id, from: held, now: Self.now, calendar: Self.calendar).allSatisfy { $0.name != "Learning to swim" })
        // Another later goes with them, though it is by itself.
        var later = held
        try later.firsts.add("Swam under water", on: "2026-12-01", for: Self.ella.id, now: Self.now, calendar: Self.calendar)
        #expect(book.suggestions(for: id, from: later, now: Self.now, calendar: Self.calendar).contains { $0.line == "Learning to swim, 1 moment more" })
        book.undo(kept: kept, in: id, now: Self.now)
        #expect(book.moments.isEmpty && book.stories[0].chapters.isEmpty)
        #expect(book.suggestions(for: id, from: held, now: Self.now, calendar: Self.calendar).count == 3, "Undone, it can be offered again")
    }

    @Test func whatIsNotWantedIsntOfferedAgain() throws {
        var (book, id) = try Self.book()
        let held = try Self.held()
        func lines() -> [String] { book.suggestions(for: id, from: held, now: Self.now, calendar: Self.calendar).map(\.name) }
        let first = try #require(book.suggestions(for: id, from: held, now: Self.now, calendar: Self.calendar).first)
        book.pass(first, in: id)
        #expect(lines() == ["Learning to swim", "2026"])
        // Taken out, it isn't put back.
        let swim = try #require(book.suggestions(for: id, from: held, now: Self.now, calendar: Self.calendar).first)
        let kept = try book.keep(swim, in: id, now: Self.now)
        book.takeOut(kept[0])
        #expect(lines() == ["2026"])
    }

    /// Two children's firsts never go in one story, and nothing sets one child beside another.
    @Test func childrenAreNeverCompared() throws {
        let held = try Self.held()
        let stories: [(String, [UUID], Bool)] = [("Both", [Self.ella.id, Self.percy.id], false), ("Our story", [], true)]
        for (title, people, isFamily) in stories {
            let (book, id) = try Self.book(title, of: people, isFamily: isFamily)
            let kinds = book.suggestions(for: id, from: held, now: Self.now, calendar: Self.calendar).flatMap(\.moments).map(\.kind)
            #expect(!kinds.isEmpty && !kinds.contains(.first), "\(title)")
        }
        let core = "Sources/InglenookCore/Stories/", views = "Shared/Views/"
        let paths = [core + "Stories.swift", core + "StoryGather.swift", core + "StoryWords.swift", core + "StoriesAsk.swift", views + "StoriesViews.swift", views + "StoryBookViews.swift"]
        let quoted = try NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)""#)
        for path in paths {
            let source = try OutsideClearingSourceTests.source(path)
            for line in source.components(separatedBy: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                for match in quoted.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                    let words = Range(match.range(at: 1), in: line).map { String(line[$0]).lowercased() } ?? ""
                    for bad in ["percentile", "average", "most children", "other children", "should have", "months old", "behind", "milestone", "on track", "score", "streak", "well done"] {
                        #expect(!words.contains(bad), "\(words)")
                    }
                }
            }
        }
        // Nor is there anywhere to put one.
        let moment = StoryMoment(storyID: UUID(), when: Self.today, at: Self.now)
        #expect(Mirror(reflecting: moment).children.compactMap(\.label) == ["id", "storyID", "chapterID", "when", "title", "words", "saidBy", "liked", "kind", "picture",
                                                                           "source", "order", "isQuiet", "justMe", "fromOther", "at"])
    }

    @Test func aVisitStaysOnThisPhoneUnlessYouSayOtherwise() throws {
        let (book, id) = try Self.book()
        let held = try Self.held()
        let moments = book.suggestions(for: id, from: held, now: Self.now, calendar: Self.calendar).flatMap(\.moments)
        let visit = try #require(moments.first { $0.kind == .visit })
        #expect(visit.title == "Gran stayed" && visit.justMe && visit.when == "2026-10-05")
        #expect(moments.first { $0.kind == .birthday }?.title == "Ella's birthday")
        // Nothing still to come.
        #expect(moments.allSatisfy { $0.when <= Self.today })
    }

    @Test func aStoryOfATimeGathersOnlyFromThen() throws {
        let held = try Self.held()
        var book = StoryBook.empty
        let ideas = book.ideas(from: held, now: Self.now, calendar: Self.calendar, most: 20)
        #expect(ideas.map(\.title) == ["Ella's story", "Percy's story", "Our story", "Ella's first year", "Our summer 2026", "Sam's story"])
        let summer = try #require(ideas.first { $0.title == "Our summer 2026" })
        let story = try book.start(summer, profiles: Self.profiles, now: Self.now)
        #expect(book.suggestions(for: story.id, from: held, now: Self.now, calendar: Self.calendar).map(\.line) == ["Days out, 2 moments"])
        #expect(!book.ideas(from: held, now: Self.now, calendar: Self.calendar, most: 20).contains(summer))
        let firstYear = try #require(ideas.first { $0.title == "Ella's first year" })
        let year = try book.start(firstYear, profiles: Self.profiles, now: Self.now)
        #expect(book.suggestions(for: year.id, from: held, now: Self.now, calendar: Self.calendar).flatMap(\.moments).allSatisfy { $0.when < "2026-08" })
    }

    // MARK: Someone who has died, and don't bring this up again

    @Test func someoneWhoHasDiedIsNeverBroughtUpUnasked() throws {
        var (book, id) = try Self.book()
        try Self.add("Gran said the sea was colder in her day", on: "2026-01-14", by: "Gran", to: id, in: &book)
        try Self.add("Paddled at the beach", on: "2026-01-15", to: id, in: &book)
        #expect(book.lookBack(at: Self.ella.id, now: Self.now, calendar: Self.calendar).count == 2)
        try book.remember("Gran")
        try book.remember("gran")
        #expect(book.remembered.count == 1)
        #expect(book.lookBack(at: Self.ella.id, now: Self.now, calendar: Self.calendar).map(\.moment.words) == ["Paddled at the beach"])
        let held = try Self.held()
        let offered = book.suggestions(for: id, from: held, now: Self.now, calendar: Self.calendar).flatMap(\.moments)
        #expect(offered.allSatisfy { !$0.title.contains("Gran") })
        // Still in the story, and still there when asked for.
        #expect(Self.words(book.partsToPlay(of: id)).count == 2)
        #expect(book.find(saidBy: "Gran", about: "the sea").count == 1)
        book.unmark(book.remembered[0].id)
        #expect(book.lookBack(at: nil, now: Self.now, calendar: Self.calendar).count == 2)
        for word in ["passed away", "lost", "sorry", "heaven", "!"] { #expect(!StoryWords.remembering.lowercased().contains(word), "\(word)") }
    }

    @Test func aChildWhoHasDiedHasNoCardOnTheirBirthdayAndNothingSuggested() throws {
        var vault = Vault.fresh
        vault.profiles = Self.profiles
        vault.gifts = GiftBook(people: [GiftPerson(name: "Ella", profileID: Self.ella.id, birthday: GiftBirthday(day: 15, month: 1))])
        let story = try vault.stories.start("Ella's story", of: [Self.ella.id], profiles: Self.profiles, now: Self.now)
        try Self.add("Sang to the ducks", on: "2026-01-14", to: story.id, in: &vault.stories)
        func birthday() -> String? { vault.birthdayToLookBack(calendarBirthdays: [], now: Self.now, calendar: Self.calendar)?.name }
        #expect(birthday() == "Ella", "A story is enough, without a first")
        try vault.stories.remember("Ella", profileID: Self.ella.id)
        #expect(birthday() == nil)
        #expect(vault.lookBack(at: Self.ella.id, now: Self.now, calendar: Self.calendar).isEmpty)
        let held = try Self.held()
        #expect(vault.stories.suggestions(for: story.id, from: held, now: Self.now, calendar: Self.calendar).isEmpty)
        let ideas = vault.stories.ideas(from: vault.storyHoldings, now: Self.now, calendar: Self.calendar)
        #expect(ideas.allSatisfy { !$0.people.contains(Self.ella.id) })
    }

    @Test func dontBringThisUpAgainHoldsEverywhere() throws {
        var vault = Vault.fresh
        vault.profiles = Self.profiles
        let first = try vault.firsts.add("Went to hospital", on: "2026-01-14", for: Self.ella.id, now: Self.now, calendar: Self.calendar)
        let story = try vault.stories.start("Ella's story", of: [Self.ella.id], profiles: Self.profiles, now: Self.now)
        #expect(vault.lookBack(at: Self.ella.id, now: Self.now, calendar: Self.calendar).firsts.count == 1)
        let suggestion = try #require(vault.stories.suggestions(for: story.id, from: vault.storyHoldings, now: Self.now, calendar: Self.calendar).first)
        let kept = try vault.stories.keep(suggestion, in: story.id, now: Self.now)
        // Each thing once, whichever place it is in.
        let both = vault.lookBack(at: Self.ella.id, now: Self.now, calendar: Self.calendar)
        #expect(both.stories.count == 1 && both.firsts.isEmpty)

        vault.stories.setQuiet(kept[0], true, now: Self.now)
        #expect(vault.lookBack(at: Self.ella.id, now: Self.now, calendar: Self.calendar).isEmpty, "Nor from the first it came from")
        #expect(vault.stories.partsToPlay(of: story.id).isEmpty && vault.stories.partsToLeave(of: story.id).isEmpty)
        #expect(Self.words(vault.stories.parts(of: story.id)) == ["Went to hospital"], "It stays in the story")
        // Not in another story either, nor once it or its story has gone.
        let other = try vault.stories.start("Ella's first year", of: [Self.ella.id], profiles: Self.profiles, now: Self.now)
        func offered() -> Bool { !vault.stories.suggestions(for: other.id, from: vault.storyHoldings, now: Self.now, calendar: Self.calendar).isEmpty }
        #expect(!offered())
        vault.stories.delete(story.id)
        #expect(!offered() && vault.lookBack(at: Self.ella.id, now: Self.now, calendar: Self.calendar).isEmpty)
        #expect(vault.firsts.first(first.id) != nil, "What it came from stays where it is")
    }

    @Test func aYearAgoTodayIsTheNearestYearFirstAndNeverOnlyAYear() throws {
        var (book, id) = try Self.book()
        for (words, when) in [("Two years", "2025-01-20"), ("One year", "2026-01-10"), ("The month", "2026-01"), ("Only a year", "2026"), ("Another time", "2026-06-01")] {
            try Self.add(words, on: when, to: id, in: &book)
        }
        let back = book.lookBack(at: nil, now: Self.now, calendar: Self.calendar)
        #expect(back.map(\.moment.words) == ["One year", "The month", "Two years"] && back.map(\.when) == ["A year ago", "A year ago", "2 years ago"])
        #expect(book.lookBack(at: Self.percy.id, now: Self.now, calendar: Self.calendar).isEmpty)
        let words = StoryWords.lookBack(LookBack(stories: back, firsts: []), calendar: Self.calendar, most: 1)
        #expect(words == "A year ago: One year. Saturday 10 January 2026.")
    }

    // MARK: Someone taken out of People

    @Test func aStoryIsNeverLostWithoutAsking() throws {
        var (book, id) = try Self.book()
        try Self.add("Sang to the ducks", to: id, in: &book)
        var profiles = Self.profiles
        #expect(book.leftBehind(profiles: profiles).isEmpty)
        _ = profiles.remove(Self.ella.id)
        #expect(book.leftBehind(profiles: profiles).map(\.title) == ["Ella's story"] && book.moments.count == 1)
        var kept = book
        kept.keep(id, now: Self.now)
        #expect(kept.leftBehind(profiles: profiles).isEmpty && kept.moments.count == 1 && kept.stories[0].people == [Self.ella.id])
        var familys = book
        familys.keep(id, asTheFamilys: true, now: Self.now)
        #expect(familys.leftBehind(profiles: profiles).isEmpty && familys.stories[0].isFamily && familys.moments.count == 1)
        book.delete(id)
        #expect(book.stories.isEmpty && book.moments.isEmpty)
        // Neither way to delete a profile takes it, and both say so.
        let views = try OutsideClearingSourceTests.source("Shared/Views/ProfilesView.swift"), app = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        #expect(views.components(separatedBy: "storyStays(").count == 3 && views.contains("StoriesLeftBehindSection()"))
        #expect(!views.contains("stories.delete") && !app.contains("stories.delete"))
    }

    // MARK: Said

    @Test func addToEllasStory() throws {
        let ducks = try #require(Self.said("Add to Ella's story: she sang to the ducks today"))
        #expect(ducks == StoryDraft(target: .of([Self.ella.id]), words: "She sang to the ducks", when: Self.today))
        #expect(Self.said("Add to Ella\u{2019}s journey that she found a crab yesterday")?.when == "2027-01-14")
        #expect(Self.said("Put we found a crab in July in our story")?.words == "We found a crab")
        #expect(Self.said("Please put she waved at the bus in Ella's story")?.words == "She waved at the bus")
        #expect(Self.said("Add to our story: we got lost in 2019")?.when == "2019")
        #expect(Self.said("Add to my story: I learned to juggle")?.target == .of([Self.sam.id]))
        #expect(Self.said("Add to Ella and Percy's story: they built a den")?.target == .of([Self.ella.id, Self.percy.id]))
        #expect(Self.said("Add to our story: Gran said the sea was colder in her day")?.saidBy == "Gran")
        #expect(Self.said("Add to Ella's story: she said the moon was following us")?.saidBy == "Ella")
        #expect(Self.said("Add to our story: he said nothing at all")?.saidBy == "")
        #expect(Self.said("Add to Robin's story: ran a marathon")?.target == .anotherAdult)
        #expect(Self.said("Add to Gran's story: she won at cards")?.target == .stranger("Gran"))
        let (book, id) = try Self.book("Our summer 2026", of: [], isFamily: true)
        #expect(Self.said("Add to our summer 2026: we lost a shoe", book: book)?.target == .titled(id))
    }

    @Test(arguments: [("we went crabbing in July", "2026-07"), ("we moved in July 2019", "2019-07"), ("we got a dog in 2019", "2019"), ("she sang three years ago", "2024"),
                      ("he fell in the pond last summer", "2026"), ("they met on 3 May 2018", "2018-05-03"), ("she laughed yesterday", "2027-01-14"), ("she laughed", "2027-01-15")])
    func whenItWas(words: String, when: String) {
        #expect(StoriesAsk.when(in: words, now: Self.now, calendar: Self.calendar).when == when, "\(words)")
    }

    /// Some time ago is asked about, and never put down as today.
    @Test(arguments: ["she fell in the pond when she was two", "Gran used to sing it", "it snowed last winter", "he once ate a whole lemon"])
    func aTimeThatIsntClearIsAsked(words: String) {
        #expect(StoriesAsk.when(in: words, now: Self.now, calendar: Self.calendar).when == nil, "\(words)")
    }

    @Test func addingBeginsAStoryThatIsntThere() throws {
        var book = StoryBook.empty
        let pair = try book.storyToAddTo(.of([Self.ella.id, Self.percy.id]), profiles: Self.profiles, now: Self.now)
        #expect(pair.title == "Ella and Percy's story")
        let again = try book.storyToAddTo(.of([Self.percy.id, Self.ella.id]), profiles: Self.profiles, now: Self.now)
        let ours = try book.storyToAddTo(.family, profiles: Self.profiles, now: Self.now)
        #expect(again.id == pair.id && ours.title == "Our story" && book.stories.count == 2)
        #expect(throws: StoryProblem.anotherAdult) { try book.storyToAddTo(.anotherAdult, profiles: Self.profiles, now: Self.now) }
        #expect(throws: StoryProblem.anotherAdult) { try book.storyToAddTo(.of([Self.robin.id]), profiles: Self.profiles, now: Self.now) }
    }

    @Test func whatDidGranSayAboutTheBeach() throws {
        var (book, id) = try Self.book("Our story", of: [], isFamily: true)
        #expect(Self.read("What did Gran say about the beach?", book: book) == nil, "Nothing of hers is kept, so it is another question")
        try Self.add("The beach was all pebbles when I was small", on: "2026-07", by: "Gran", to: id, in: &book)
        try Self.add("Never trust a seagull", on: "2026-08", by: "Gran", to: id, in: &book)
        #expect(Self.read("What did Gran say about the beach?", book: book) == .said(by: "Gran", about: "the beach"))
        let found = book.find(saidBy: "Gran", about: "the beach")
        #expect(StoryWords.said(found, by: "Gran", calendar: Self.calendar) == "July 2026: The beach was all pebbles when I was small.")
        #expect(book.find(saidBy: "gran", about: "").map(\.words) == ["Never trust a seagull", "The beach was all pebbles when I was small"])
        #expect(book.find(saidBy: "Gran", about: "the train").isEmpty && book.find(saidBy: "Percy", about: "").isEmpty)
        #expect(Self.read("What did the school say about the trip?", book: book) == nil)
    }

    @Test func aYearAgoAndReadMeTheStory() throws {
        let (book, id) = try Self.book()
        #expect(Self.read("A year ago today", book: book) == .lookBack(nil))
        #expect(Self.read("What were we doing a year ago?", book: book) == .lookBack(nil))
        #expect(Self.read("What was Ella doing a year ago?", book: book) == .lookBack(Self.ella.id))
        #expect(Self.read("What was Percy doing a year ago?", book: book) == nil, "Firsts answers that")
        #expect(Self.read("Read me Ella's story", book: book) == .open(.titled(id)))
        #expect(Self.read("Play our story", book: book) == .open(.family))
    }

    @Test func thatIsAboutTheLastOne() {
        for text in ["Don't bring that up again", "Please don't mention that again", "never show me that again"] {
            #expect(Self.read(text, follows: true) == .quiet, "\(text)")
            #expect(Self.read(text) == nil, "\(text)")
        }
        #expect(Self.read("Take that out", follows: true) == .takeOut)
        #expect(Self.read("Change that to: she sang to the swans", follows: true) == .reword("She sang to the swans"))
    }

    @Test(arguments: ["Tell us a story", "Read me a bedtime story", "Add milk to the shopping list", "A year ago today", "What's on today?", "Put the bins out", "Read me my questions",
                      "Ella took her first steps today", "Read Goldilocks' story", "Show me photos of Ella", "What did Robin say about dinner?", "Take it out of the oven",
                      "Add swimming to Ella's calendar", "What was Ella doing a year ago?", "Change it to Friday"])
    func anOrdinaryQuestionGoesOnAsUsual(text: String) {
        #expect(Self.read(text) == nil, "\(text)")
    }

    // MARK: Apple's on-device model may only name a chapter

    @Test func aNameMayUseOnlyTheFamilysOwnWords() throws {
        var (book, id) = try Self.book("Our story", of: [], isFamily: true)
        let crab = try Self.add("Found a crab at the harbour", to: id, in: &book)
        #expect(StoryNaming.checked("\"Our day at the harbour.\"", for: [crab]) == "Our day at the harbour")
        for bad in ["A magical adventure", "Brave little crab", "", "the day out", "Found a crab at the harbour with a crab and a crab"] {
            #expect(StoryNaming.checked(bad, for: [crab]) == nil, "\(bad)")
        }
        let prompt = try #require(StoryNaming.prompt(for: [crab], in: book))
        #expect(prompt.contains("Found a crab"))
        #expect(StoryNaming.prompt(for: [], in: book) == nil)
        let mine = try Self.add("Cried at the harbour", justMe: true, to: id, in: &book), quiet = try Self.add("Lost the dog", quiet: true, to: id, in: &book)
        let first = StoryMoment(storyID: id, when: Self.today, words: "Took her first steps", kind: .first, at: Self.now)
        for private_ in [mine, quiet, first] { #expect(StoryNaming.prompt(for: [crab, private_], in: book) == nil, "\(private_.words)") }
        try book.remember("Gran")
        let gran = try Self.add("Gran waved", to: id, in: &book)
        #expect(StoryNaming.prompt(for: [gran], in: book) == nil)
    }

    // MARK: Leaving

    @Test func aPageNeedsNothingAndHidesNothing() throws {
        var (book, id) = try Self.book("Ella & <Percy>", of: [Self.ella.id, Self.percy.id])
        let ducks = try Self.add("Sang to the \"ducks\"\n<script>alert(1)</script>", on: "2026-07-14", by: "Gran", picture: StoryPicture(.photos, id: "CANARY-photo"), to: id, in: &book)
        try Self.add("CANARY just me", justMe: true, to: id, in: &book)
        try Self.add("CANARY quiet", quiet: true, to: id, in: &book)
        let page = StoryPage.html(title: book.stories[0].title, parts: book.partsToLeave(of: id), pictures: [ducks.id: Data([1, 2, 3])], calendar: Self.calendar)
        #expect(page.contains("<h1>Ella &amp; &lt;Percy&gt;</h1>") && page.contains("Tuesday 14 July 2026") && page.contains("Gran said it"))
        #expect(page.contains("data:image/jpeg;base64,AQID") && !page.contains("CANARY"))
        for bad in ["<script", "http:", "https:", "<a ", "<link", "@import", "url("] { #expect(!page.lowercased().contains(bad), "\(bad)") }
        #expect(StoryWords.leavesTitle.contains("lock") && StoryWords.leaves.contains("can't take it back"))
    }

    // MARK: The vault

    static func filled() throws -> Vault {
        var vault = Vault.fresh
        vault.profiles = profiles
        let story = try vault.stories.start("CANARY story", of: [ella.id], profiles: profiles, now: now)
        try vault.stories.addChapter("CANARY chapter", to: story.id, now: now)
        try add("CANARY words", on: "2026-01-15", by: "CANARY gran", picture: StoryPicture(.photos, id: "CANARY-photo"), to: story.id, in: &vault.stories)
        try vault.stories.remember("CANARY name")
        return vault
    }

    @Test func anOlderVaultOpensAndANewOneComesBackWhole() throws {
        let vault = try Self.filled()
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        func opened() throws -> Vault { try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)) }
        #expect(try opened().stories == vault.stories)
        #expect(Vault.fresh.stories == .empty && Vault.fresh.stories.isEmpty)
        json["stories"] = nil
        #expect(try opened().stories == .empty)
        json["stories"] = "later"
        #expect(try opened().stories == .empty)
        // From a newer version: a kind and a place for a picture this one hasn't got leave the words.
        let id = UUID().uuidString
        let moment: [String: Any] = ["id": UUID().uuidString, "storyID": id, "when": "2026", "words": "Whistled", "kind": "music", "picture": ["place": "moon", "id": "1"]]
        json["stories"] = ["stories": [["id": id, "title": "Ella's story"]], "moments": [moment]] as [String: Any]
        let newer = try opened().stories
        #expect(newer.moments.map(\.kind) == [.other] && newer.moments[0].picture == nil && newer.moments[0].words == "Whistled")
        #expect(newer.stories[0].justMe, "Without a word on it, it stays here")
    }

    @Test func oneThatCannotBeReadIsNoticed() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.filled())) as? [String: Any])
        json["stories"] = ["stories": [["title": "No id"]], "moments": [], "remembered": [], "passed": []] as [String: Any]
        let read = try VaultCrypto.read(plain: JSONSerialization.data(withJSONObject: json))
        #expect(read.lost == ["stories"] && VaultLoss.sections["stories"] != nil)
    }

    @Test func anEncryptedCopyCarriesThem() throws {
        let vault = try Self.filled(), copy = vault.forAnotherDevice()
        #expect(copy.stories == vault.stories && Vault.fresh.restoring(copy).stories == vault.stories)
        #expect(EncryptedCopyReminder.hasSomethingToKeep(vault))
    }

    // MARK: Where they never go

    @Test func notOutsideTheLockOnAnotherDeviceOrToAnApp() throws {
        var vault = try Self.filled()
        vault.briefing = BriefingSettings(level: .details)
        for connector in ConnectorID.allCases { vault.policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: connector) }
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        let devices = try vault.ownDeviceRecords().values.map { String(decoding: $0, as: UTF8.self) }.joined()
        #expect(!outside.contains("CANARY") && !devices.contains("CANARY"))
        #expect(OwnDeviceSection(rawValue: "stories") == nil && NeverOutside.Kind.allCases.contains(.stories))
        let told = PromptBuilder.system(policy: vault.policy, people: vault.people, now: Self.now, timeZone: Self.calendar.timeZone)
        let brief = ProfileBrief.items(vault.profiles, level: .full, now: Self.now, calendar: Self.calendar)
        #expect(!told.contains("CANARY") && brief.allSatisfy { !"\($0)".contains("CANARY") })
        // No tool adds, reads or changes one, and nothing is learned from them.
        for word in ["story.", "stories", "memories"] {
            #expect(ToolDescriptor.all.allSatisfy { !$0.id.lowercased().contains(word) }, "\(word)")
            #expect(LearningSource.allCases.allSatisfy { !$0.rawValue.lowercased().contains(word) }, "\(word)")
            #expect(ConnectorManifest.all.allSatisfy { !$0.name.lowercased().contains(word) }, "\(word)")
        }
    }

    /// No brain, connector, home, Board, widget, notification, Siri intent or learning code so much as names them.
    @Test func nothingThatCouldSendOrShowThemNamesThem() throws {
        var files = try RepositoryRulesTests.swiftFiles(in: ["Widget", "ShareExtension", "Shared/Briefing", "Shared/Intents", "Shared/Capture",
                                                            "Sources/InglenookCore/Brain", "Sources/InglenookCore/Connector", "Sources/InglenookCore/HomeLink",
                                                            "Sources/InglenookCore/Shield", "Sources/InglenookCore/Skills", "Sources/InglenookCore/Access",
                                                            "Sources/InglenookCore/WebSearch", "Sources/InglenookCore/Egress", "Sources/InglenookCore/Briefing"])
        // The one file that may ask Apple's on-device model, for a chapter's name.
        let naming = "Shared/Brain/StoryNamingOnDevice.swift"
        files += try RepositoryRulesTests.swiftFiles(in: ["Shared/Brain"]).filter { !$0.path.hasSuffix(naming) }
        files += try RepositoryRulesTests.swiftFiles(in: ["Shared/Views"]).filter { $0.path.contains("Board") || $0.path.contains("ChildFrame") || $0.path.contains("HomeLink") }
        files += try RepositoryRulesTests.swiftFiles(in: ["Shared/Model"]).filter { file in
            ["Scheduler", "Nudges", "DockedBoard", "HomeLink", "HomeExtras", "HomeControl", "OwnDevices", "WebSearch"].contains { file.path.contains($0) }
        }
        #expect(files.count > 60)
        for file in files {
            for word in ["StoryBook", "vault.stories", "StoryMoment", "FamilyStory", "StoriesAsk", "StoryWords", "StoriesView"] {
                #expect(!file.source.contains(word), "\(file.path) names \(word)")
            }
        }
        for path in ["Shared/Model/AppModel+Stories.swift", "Shared/Views/StoriesViews.swift", "Shared/Views/StoryBookViews.swift", naming] {
            let source = try OutsideClearingSourceTests.source(path)
            for word in ["GuardedHTTP", "InlineAsk", "ask(asked", "PrivateCloud", "remember(question", "UNUserNotification"] { #expect(!source.contains(word), "\(path): \(word)") }
        }
        // Only what `StoryNaming` allows is shown to it, and what comes back is checked.
        let model = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Stories.swift")
        #expect(model.contains("StoryNaming.prompt(for:") && model.contains("StoryNaming.checked("))
        #expect(try OutsideClearingSourceTests.source(naming).contains("OnDeviceModel.session("))
    }

    /// What is said is read here before a brain could be asked, and the turn goes no further.
    @Test func aTurnAboutThemStaysHere() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        let say = try #require(OutsideClearingSourceTests.body(of: "    func say(_ question: String", in: app))
        let kept = try #require(say.range(of: "answerStories(asked")), asked = try #require(say.range(of: "try await ask(asked"))
        let web = try #require(say.range(of: "answerFromWeb(asked"))
        #expect(kept.lowerBound < asked.lowerBound && kept.lowerBound < web.lowerBound)
        let stories = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Stories.swift")
        #expect(stories.contains("keepHere(id, stories: turn)") && stories.contains("guard mayKeepStories"))
        // A Shortcut's words wait for a tap (rule 4).
        #expect(stories.contains("if handedOver { return finish(FirstsWords.handedOver, .waiting(draft)) }"))
        let firsts = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Firsts.swift")
        let staysHere = try #require(OutsideClearingSourceTests.body(of: "func staysHere(", in: firsts))
        #expect(staysHere.contains("StoriesAsk.read("))
    }

    /// A picture is named and read live, and never copied, sent or shared with the family.
    @Test func aPictureIsOnlyEverNamed() throws {
        let vault = try Self.filled()
        let json = String(decoding: try JSONEncoder().encode(vault.stories), as: UTF8.self)
        #expect(json.contains("CANARY-photo") && !json.contains("jpeg"))
        // One from the home is both adults', and is never written down, on paper or in a file.
        #expect(StoryPicture(.photos, id: "x").mayLeave && !StoryPicture(.home, id: "x").mayLeave)
        #expect(Mirror(reflecting: StoryPicture(.photos, id: "x")).children.compactMap(\.label) == ["place", "id"])
        let live = try OutsideClearingSourceTests.source("Shared/Sources/LivePicture.swift")
        #expect(live.contains("vault.policy.allows(.read, on: .photos)") && live.contains("guard mayKeepStories"))
        for path in ["Shared/Model/AppModel+Stories.swift", "Shared/Views/StoriesViews.swift", "Shared/Views/StoryBookViews.swift", "Shared/Sources/LivePicture.swift"] {
            let source = try OutsideClearingSourceTests.source(path)
            for word in ["loadTransferable", "write(to:", "temporaryDirectory", "CollectionPictureStore()"] { #expect(!source.contains(word), "\(path): \(word)") }
        }
    }

    /// Printed or saved only by the person's own tap, after the warning, each time.
    @Test func leavingIsWarnedAboutEachTime() throws {
        let views = try OutsideClearingSourceTests.source("Shared/Views/StoryBookViews.swift"), rest = try OutsideClearingSourceTests.source("Shared/Views/StoriesViews.swift")
        #expect(views.contains("StoryWords.leavesTitle") && views.contains("StoryWords.leaves)"))
        #expect(!views.contains("ShareLink(") && !rest.contains("ShareLink("))
        let home = try OutsideClearingSourceTests.source("Shared/Views/HomeDayView.swift")
        #expect(!home.contains("StoryBook") && !home.contains("vault.stories"))
    }
}
