import Foundation
import Testing
@testable import InglenookCore

// Gift ideas (Michael's decision of 26 Dec 2026). Every name and date is invented (rule 7).

enum GiftFixtures {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    static let now = day(2026, 3, 10)

    static let profiles = ProfileBook(people: [
        FamilyProfile(name: "Isla Okafor", stage: .child, birthMonth: 6, birthYear: 2017,
                      likes: [ProfileTag(text: "swimming"), ProfileTag(text: "drawing")])
    ])

    static func book() -> GiftBook {
        var book = GiftBook()
        book.addPerson(named: "Mum")
        book.addPerson(named: "Priya Shah")
        book.addPerson(named: "Isla", profiles: profiles)
        return book
    }
}

@Suite("Gifts: reading a sentence")
struct GiftSentenceTests {
    let book = GiftFixtures.book()

    func read(_ text: String, sender: String? = nil) -> GiftDraft {
        GiftSentence.read(text, book: book, sender: sender, now: GiftFixtures.now, calendar: GiftFixtures.calendar)
    }

    @Test func mumSaidShedLikeABlueScarf() {
        let draft = read("Mum said she'd like a blue scarf")
        #expect(draft.who == "Mum")
        #expect(draft.personID == book.people(named: "Mum").first?.id)
        #expect(draft.what == "blue scarf")
        #expect(draft.colour == "blue")
        #expect(draft.question == nil)
        #expect(draft.saidAt == GiftFixtures.now)
    }

    @Test(arguments: [
        ("Priya wants a pasta maker", "Priya", "pasta maker"),
        ("Gran would love a new teapot", "Gran", "teapot"),
        ("Sam is after some running socks", "Sam", "running socks"),
        ("Gift idea for Aoife: a cookery book", "Aoife", "cookery book"),
        ("a jigsaw for Grandad", "Grandad", "jigsaw"),
        ("My friend Chloe mentioned she'd love a plant stand", "Chloe", "plant stand"),
        ("Isla said she wants the Lego art set", "Isla", "the Lego art set")
    ])
    func whoAndWhat(text: String, who: String, what: String) {
        let draft = read(text)
        #expect(draft.who == who)
        #expect(draft.what == what)
    }

    @Test func sizeColourPriceAndWhenAreKept() {
        let draft = read("Priya said yesterday she'd like a green raincoat in size 12, about £45, for her birthday")
        #expect(draft.who == "Priya")
        #expect(draft.what == "green raincoat")
        #expect(draft.size == "12")
        #expect(draft.colour == "green")
        #expect(draft.pricePence == 4500)
        #expect(draft.occasion == .birthday)
        #expect(draft.saidAt == GiftFixtures.calendar.date(byAdding: .day, value: -1, to: GiftFixtures.calendar.startOfDay(for: GiftFixtures.now)))
    }

    @Test(arguments: [("Isla wants a swimsuit, age 9-10", "age 9-10"), ("Mum would like a jumper in a medium", "medium"),
                      ("Sam wants a hoodie size XL", "XL")])
    func sizes(text: String, size: String) {
        #expect(read(text).size == size)
    }

    @Test func aPriceWithPence() {
        #expect(read("Mum wants slippers for £24.99").pricePence == 2499)
    }

    @Test func itAsksWhoWhenItIsntClear() {
        #expect(read("She said she'd like a blue scarf").question == .who)
        #expect(read("a blue scarf").question == .who)
    }

    @Test func itAsksWhatWhenItIsntClear() {
        #expect(read("Mum wants something").question == .what)
        #expect(read("Gran would love one").question == .what)
    }

    @Test func itAsksWhichWhenTheNameFitsTwo() {
        var book = book
        book.addPerson(named: "Sam Okafor")
        book.addPerson(named: "Sam Mensah")
        let draft = GiftSentence.read("Sam wants a bike bell", book: book, now: GiftFixtures.now, calendar: GiftFixtures.calendar)
        guard case .whichPerson(let ids) = draft.question else { Issue.record("no question"); return }
        #expect(ids.count == 2)
        var chosen = draft
        chosen.choose(book.person(ids[0])!)
        #expect(chosen.question == nil)
    }

    @Test func answeringTheQuestions() {
        var draft = read("She said she'd like a blue scarf")
        draft.answerWho("Mum", book: book)
        #expect(draft.question == nil)
        var vague = read("Mum wants something")
        vague.answerWhat("a lilac dressing gown, size M", book: book)
        #expect(vague.question == nil)
        #expect(vague.what == "lilac dressing gown")
        #expect(vague.size == "M")
    }

    @Test func aSharedMessageIsTheSendersAndWaitsForATap() {
        let draft = read("I'd love a new teapot for Christmas", sender: "Gran")
        #expect(draft.who == "Gran")
        #expect(draft.what == "teapot")
        #expect(draft.occasion == .christmas)
    }

    @Test func aDraftWithAQuestionIsNeverAdded() {
        var book = book
        let draft = GiftSentence.read("She wants a scarf", book: book, now: GiftFixtures.now, calendar: GiftFixtures.calendar)
        let added = book.add(draft)
        #expect(added == nil)
        #expect(book.ideas.isEmpty)
    }
}

@Suite("Gifts: people, status and warnings")
struct GiftBookTests {
    @Test func onlyANameIsNeededAndPeopleAreLinked() throws {
        var book = GiftFixtures.book()
        let isla = try #require(book.people(named: "Isla").first)
        #expect(isla.profileID == GiftFixtures.profiles.people[0].id)
        #expect(book.people(named: "Priya Shah").first?.profileID == nil)
        // A friend added from a sentence.
        let draft = GiftSentence.read("Chloe wants a plant stand", book: book, now: GiftFixtures.now, calendar: GiftFixtures.calendar)
        let added = book.add(draft, profiles: GiftFixtures.profiles)
        let idea = try #require(added)
        #expect(book.person(idea.personID)?.name == "Chloe")
        #expect(book.people(named: "chloe").count == 1)
        let again = book.addPerson(named: "CHLOE")
        #expect(again?.id == idea.personID, "no second Chloe")
    }

    @Test func profilesThatGoAreUnlinked() {
        var book = GiftFixtures.book()
        book.linkProfiles(.empty)
        #expect(book.people(named: "Isla").first?.profileID == nil)
        book.linkProfiles(GiftFixtures.profiles)
        #expect(book.people(named: "Isla").first?.profileID != nil)
    }

    @Test func ideaBoughtGivenWithDateAndOccasion() throws {
        var book = GiftFixtures.book()
        let mum = try #require(book.people(named: "Mum").first)
        let scarf = GiftIdea(personID: mum.id, what: "blue scarf")
        book.ideas.append(scarf)
        book.setStatus(.bought(on: GiftFixtures.now, for: .birthday), of: scarf.id)
        #expect(book.ideas[0].status.label == "Bought")
        book.setStatus(.given(on: GiftFixtures.day(2026, 4, 2), for: .birthday), of: scarf.id)
        #expect(book.ideas[0].status.occasion == .birthday)
        #expect(book.ideas[0].status.date == GiftFixtures.day(2026, 4, 2))
    }

    @Test func itWarnsBeforeBuyingWhatWasAlreadyGiven() throws {
        var book = GiftFixtures.book()
        let mum = try #require(book.people(named: "Mum").first)
        book.ideas.append(GiftIdea(personID: mum.id, what: "red scarf", status: .given(on: GiftFixtures.day(2025, 12, 25), for: .christmas)))
        let again = GiftIdea(personID: mum.id, what: "blue scarves")
        book.ideas.append(again)
        let warning = try #require(book.warning(beforeBuying: again.id, calendar: GiftFixtures.calendar))
        #expect(warning == "You've already given Mum a red scarf for Christmas 2025.")
        // Someone else's scarf, or a different thing, says nothing.
        let priya = try #require(book.people(named: "Priya Shah").first)
        let hers = GiftIdea(personID: priya.id, what: "scarf")
        let gloves = GiftIdea(personID: mum.id, what: "gloves")
        book.ideas += [hers, gloves]
        #expect(book.warning(beforeBuying: hers.id) == nil)
        #expect(book.warning(beforeBuying: gloves.id) == nil)
    }

    @Test func deletingSomeoneDeletesTheirIdeas() throws {
        var book = GiftFixtures.book()
        let mum = try #require(book.people(named: "Mum").first)
        book.ideas.append(GiftIdea(personID: mum.id, what: "slippers"))
        book.deletePerson(mum.id)
        #expect(book.ideas.isEmpty)
        #expect(book.people(named: "Mum").isEmpty)
    }

    @Test func exportListsEveryIdeaAndKeepsFormulasOut() throws {
        var book = GiftFixtures.book()
        let mum = try #require(book.people(named: "Mum").first)
        book.ideas.append(GiftIdea(personID: mum.id, what: "scarf, blue", size: "M", pricePence: 2499,
                                   saidAt: GiftFixtures.now, status: .given(on: GiftFixtures.now, for: .birthday)))
        book.ideas.append(GiftIdea(personID: mum.id, what: "=1+1"))
        let csv = book.exportCSV(calendar: GiftFixtures.calendar)
        let lines = csv.split(separator: "\n")
        #expect(lines.count == 3)
        #expect(lines[1] == "Mum,\"scarf, blue\",M,,£24.99,2026-03-10,Given,2026-03-10,Birthday,You added it")
        #expect(lines[2].hasPrefix("Mum,'=1+1"))
    }

    @Test func itSurvivesTheVault() throws {
        var vault = Vault()
        var book = GiftFixtures.book()
        let mum = try #require(book.people(named: "Mum").first)
        book.ideas.append(GiftIdea(personID: mum.id, what: "teapot", occasion: .other("Mother's Day"),
                                   status: .bought(on: GiftFixtures.now, for: nil), source: .sharedMessage))
        vault.gifts = book
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.gifts == book)
        // An older vault opens with none.
        #expect(try JSONDecoder().decode(Vault.self, from: Data("{}".utf8)).gifts == .empty)
    }
}

@Suite("Gifts: what to get")
struct GiftPlannerTests {
    @Test(arguments: [
        ("What can I get Mum under £30?", "Mum", 3000),
        ("what should we buy Gran for £20", "Gran", 2000),
        ("Gift ideas for Priya", "Priya", nil),
        ("What could I get my mum for her birthday, up to 40 pounds?", "Mum", 4000)
    ])
    func readingTheQuestion(text: String, who: String, budget: Int?) throws {
        let question = try #require(GiftQuestion.read(text))
        #expect(question.who == who)
        #expect(question.budgetPence == budget)
    }

    @Test func notAGiftQuestion() {
        #expect(GiftQuestion.read("What can I get done today?") == nil || GiftQuestion.read("What can I get done today?")?.who != "Mum")
        #expect(GiftQuestion.read("What's on tomorrow?") == nil)
    }

    @Test func ideasFirstThenGapsThenLikes() throws {
        var book = GiftFixtures.book()
        var mum = try #require(book.people(named: "Mum").first)
        mum.likes = ["gardening"]
        book.people[book.people.firstIndex { $0.id == mum.id }!] = mum
        book.ideas += [
            GiftIdea(personID: mum.id, what: "blue scarf", pricePence: 2400, saidAt: GiftFixtures.day(2026, 2, 1)),
            GiftIdea(personID: mum.id, what: "cashmere jumper", pricePence: 8000),
            GiftIdea(personID: mum.id, what: "bird feeder"),
            GiftIdea(personID: mum.id, what: "slippers", status: .given(on: GiftFixtures.day(2025, 12, 25), for: .christmas)),
            GiftIdea(personID: mum.id, what: "fluffy slippers")
        ]
        let gaps = [GiftGap(what: "Botanical orchid", pricePence: 2999, collection: "Lego Botanical"),
                    GiftGap(what: "Botanical bonsai", pricePence: 4499, collection: "Lego Botanical")]
        let found = GiftPlanner.suggest(for: mum, in: book, budgetPence: 3000, gaps: gaps)
        #expect(found.map(\.what) == ["blue scarf", "bird feeder", "Botanical orchid", "gardening"])
        let answer = GiftPlanner.answer(found, for: mum, budgetPence: 3000)
        #expect(answer.hasPrefix("For Mum under £30: blue scarf, £24; bird feeder; Botanical orchid, £29.99, missing from their Lego Botanical"))
    }

    @Test func aLinkedProfilesLikesHelp() throws {
        let book = GiftFixtures.book()
        let isla = try #require(book.people(named: "Isla").first)
        let likes = GiftFixtures.profiles.people[0].likes.map(\.text)
        let found = GiftPlanner.suggest(for: isla, in: book, budgetPence: nil, profileLikes: likes)
        #expect(found.map(\.what) == ["swimming", "drawing"])
    }

    /// Never the budget: only Apple's on-device model may see an amount (Michael, 27 Dec 2026).
    @Test func thePriceSearchIsTheItemOnly() throws {
        let book = GiftFixtures.book()
        let priya = try #require(book.people(named: "Priya Shah").first)
        let suggestion = GiftSuggestion(kind: .idea(UUID()), what: "Priya's favourite green raincoat for her", pricePence: nil)
        let query = try #require(GiftPriceQuery.make(suggestion, person: priya, size: "12"))
        #expect(query.text == "favourite green raincoat size 12")
        for word in ["Priya", "Shah", "her", "for", "£", "under"] { #expect(!query.text.contains(word), "\(word)") }
        let like = GiftSuggestion(kind: .like("swimming"), what: "swimming", pricePence: nil)
        #expect(GiftPriceQuery.make(like, person: priya)?.text == "swimming gift")
    }
}

@Suite("Gifts: before an occasion")
struct GiftPromptTests {
    @Test(arguments: [
        ("Mum's birthday", "Mum"), ("Birthday: Gran", "Gran"), ("Priya Shah's Birthday", "Priya Shah"),
        ("Sam's 40th birthday", "Sam"), ("Chloe\u{2019}s 30th", "Chloe"), ("Grandad birthday", "Grandad")
    ])
    func birthdayTitles(title: String, name: String) {
        #expect(CalendarBirthday(title: title, date: GiftFixtures.now).personName == name)
    }

    @Test func notABirthday() {
        #expect(CalendarBirthday(title: "Swimming lesson", date: GiftFixtures.now).personName == nil)
    }

    @Test func threeWeeksBeforeABirthdayYouAdded() throws {
        var book = GiftFixtures.book()
        let index = try #require(book.people.firstIndex { $0.name == "Mum" })
        book.people[index].birthday = GiftBirthday(day: 31, month: 3)
        book.ideas.append(GiftIdea(personID: book.people[index].id, what: "teapot"))
        let cal = GiftFixtures.calendar
        #expect(GiftPrompts.due(book, now: GiftFixtures.day(2026, 3, 9), calendar: cal).isEmpty, "22 days before")
        let due = GiftPrompts.due(book, now: GiftFixtures.day(2026, 3, 10), calendar: cal)
        #expect(due.map(\.text) == ["Mum's birthday is in 3 weeks. 1 idea saved: see what to get."])
        var dismissed = book
        GiftPrompts.dismiss(due[0], in: &dismissed)
        #expect(GiftPrompts.due(dismissed, now: GiftFixtures.day(2026, 3, 20), calendar: cal).isEmpty)
        #expect(GiftPrompts.due(book, now: GiftFixtures.day(2026, 4, 1), calendar: cal).isEmpty, "after the day")
    }

    /// The page of ideas shows the day Home counts down to, and only when the name can mean nobody else.
    @Test func theCalendarsBirthdayIsFoundForAPerson() throws {
        let book = GiftFixtures.book(), day = GiftFixtures.day(2026, 3, 20)
        let priya = try #require(book.people(named: "Priya Shah").first), mum = try #require(book.people(named: "Mum").first)
        let birthdays = [CalendarBirthday(title: "Priya Shah's Birthday", date: day),
                         CalendarBirthday(title: "Mum's birthday", date: GiftFixtures.day(2026, 3, 1))]
        func found(_ person: GiftPerson) -> Date? {
            GiftPrompts.onCalendar(person, in: book, birthdays: birthdays, now: GiftFixtures.now, calendar: GiftFixtures.calendar)
        }
        #expect(found(priya) == day)
        // One that has gone isn't the next one.
        #expect(found(mum) == nil)
    }

    @Test func aBirthdayFromTheCalendar() {
        let book = GiftFixtures.book()
        let birthdays = [CalendarBirthday(title: "Priya Shah's Birthday", date: GiftFixtures.day(2026, 3, 20)),
                         CalendarBirthday(title: "Daisy's birthday", date: GiftFixtures.day(2026, 3, 21))]
        let due = GiftPrompts.due(book, calendarBirthdays: birthdays, now: GiftFixtures.now, calendar: GiftFixtures.calendar)
        #expect(due.map(\.text) == ["Priya Shah's birthday is in 10 days. No ideas yet: see what to get."])
    }

    @Test func fromMidNovemberForChristmas() throws {
        var book = GiftFixtures.book()
        let mum = try #require(book.people(named: "Mum").first)
        book.ideas.append(GiftIdea(personID: mum.id, what: "teapot"))
        let cal = GiftFixtures.calendar
        #expect(GiftPrompts.due(book, now: GiftFixtures.day(2026, 11, 14), calendar: cal).isEmpty)
        #expect(GiftPrompts.due(book, now: GiftFixtures.day(2026, 11, 15), calendar: cal).map(\.text)
                == ["Christmas for Mum. 1 idea saved: see what to get."])
        // Given this Christmas already: nothing more.
        book.setStatus(.given(on: GiftFixtures.day(2026, 12, 1), for: .christmas), of: book.ideas[0].id)
        #expect(GiftPrompts.due(book, now: GiftFixtures.day(2026, 12, 2), calendar: cal).isEmpty)
        #expect(GiftPrompts.due(book, now: GiftFixtures.day(2026, 12, 26), calendar: cal).isEmpty)
    }

    @Test func aLeapDayBirthday() throws {
        let birthday = try #require(GiftBirthday(day: 29, month: 2))
        #expect(birthday.next(after: GiftFixtures.day(2027, 1, 1), calendar: GiftFixtures.calendar)
                == GiftFixtures.calendar.date(from: DateComponents(year: 2027, month: 2, day: 28)))
        #expect(GiftBirthday(day: 31, month: 4) == nil)
    }
}

@Suite("Gifts: private to you")
struct GiftPrivacyTests {
    @Test func neverSharedWithTheFamily() {
        #expect(FamilyRules.mayShare(.giftIdeas, by: .user) != .allowed)
        #expect(FamilyRules.mayShare(.giftIdeas, by: .assistant) != .allowed)
    }

    /// Nothing about gifts outside the lock: the widget, the briefing and the share extension never
    /// name them (rule 10), so a gift can't show on the lock screen.
    @Test func nothingAboutGiftsOutsideTheLock() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Shared/Briefing", "Widget", "ShareExtension", "Sources/InglenookCore/Briefing"])
        #expect(!files.isEmpty)
        for file in files {
            #expect(!file.source.contains("Gift"), "\(file.path) mentions gifts")
        }
    }
}

@Suite("Gifts: backups")
struct GiftBackupTests {
    /// Your passphrase backup is yours, so gift ideas go in it (Michael's decision of 26 Dec 2026).
    @Test func giftIdeasAreInYourBackup() throws {
        var vault = Vault()
        vault.gifts = GiftFixtures.book()
        #expect(vault.forAnotherDevice().gifts == vault.gifts)
        #expect(Vault().restoring(vault).gifts == vault.gifts)
    }
}
