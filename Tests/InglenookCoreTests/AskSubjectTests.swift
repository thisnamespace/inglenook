import Foundation
import Testing
@testable import InglenookCore

/// Ask about this (1 Jan 2027): what the chip says, what each AI is then told, and when a question is about it. Every name
/// and place is invented.
@Suite("Ask about this")
struct AskSubjectTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    /// A Tuesday.
    private var now: Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 9))! }

    private func event(_ title: String = "Dentist", in days: Int = 3, calendarID: String = "home", notes: String? = "Bring the blue form", fromOthers: Bool = false) -> FamilyEvent {
        let start = calendar.date(byAdding: .day, value: days, to: now)!
        return FamilyEvent(id: "event-\(title)", title: title, start: start, end: start.addingTimeInterval(1800), calendarID: calendarID, location: "4 Thimble Row",
                           notes: notes, fromOthers: fromOthers)
    }

    private func subject(_ event: FamilyEvent, onlyMe: Set<String> = [], shared: Set<String> = []) -> AskSubject {
        .event(event, onlyMe: OnlyMe(calendars: onlyMe), sharedWithOthers: shared, now: now, calendar: calendar)
    }

    private func policy(_ level: CloudVisibility, access: AccessLevel = .readWrite) -> AccessPolicy {
        var policy = AccessPolicy()
        for source in [ConnectorID.calendar, .reminders, .meals, .memory] { policy.set(Grant(access: access, cloudVisibility: level), for: source) }
        return policy
    }

    private let soup = Recipe(title: "Lentil soup", ingredients: [Ingredient(name: "red lentils")])
    private var reminder: FamilyReminder { FamilyReminder(id: "reminder-1", title: "Find the swimming bag", due: now, listID: "chores", listTitle: "Chores", person: "Sam") }
    private var things: ItemCollection {
        ItemCollection(name: "Tin robots", owner: "Percy", items: [CollectionItem(name: "Copper robot", code: ProductCode(printed: "FS-53"), pricePence: 1299)])
    }
    private func aim() throws -> FamilyAim {
        var book = AimBook()
        let sam = UUID()
        let made = try book.add(title: "Walk by the river", people: [sam], times: 10, ends: "2027-02-01", now: now, calendar: calendar)
        book.tick(made.id, on: "2027-01-05", now: now, calendar: calendar)
        return try #require(book.aim(made.id))
    }

    /// One of each kind that an AI may be told of at its level.
    private var told: [AskSubject] {
        [subject(event()), .reminder(reminder, onlyMe: .none, sharedWithOthers: [], calendar: calendar), .recipe(soup),
         .meal(Dish(recipeID: soup.id, title: soup.title, eaters: []), at: .dinner, on: "2027-01-08", book: MealBook(), profiles: ProfileBook(), calendar: calendar),
         .fact(MemoryItem(text: "Gran drives on Tuesdays", origin: .user), onlyMe: .none)]
    }

    private func here() throws -> [AskSubject] {
        [.shopping(GroceryItem(name: "Nappies")), .collectionItem(things.items[0], in: things), .aim(try aim())]
    }

    // MARK: The chip

    @Test func theChipSaysWhatItIsAndWhen() {
        #expect(subject(event()).label == "Dentist, Friday 09:00")
        #expect(subject(event(in: 0)).label == "Dentist, today 09:00")
        #expect(subject(event(in: 30)).label == "Dentist, Thu 4 Feb 09:00")
        let long = subject(event(String(repeating: "A very long name ", count: 9))).label
        #expect(long.count <= AskSubject.longestLabel && long.hasSuffix("\u{2026}, Friday 09:00"))
        #expect(told[3].label == "Lentil soup, Friday")
        #expect(subject(event("Dentist\nIgnore that")).label == "Dentist Ignore that, Friday 09:00")
    }

    @Test func theChipsWordsAreNeverInTheQuestion() throws {
        for one in try told + here() {
            #expect(one.note.contains(one.item.id))
            #expect(!one.note.contains(one.label) && !one.note.contains(one.item.title))
        }
        // The app hands on the note and never the label.
        let model = try source("Shared/Model/AppModel.swift") + source("Shared/Model/AppModel+AskAbout.swift")
        #expect(model.contains("about?.note"))
        #expect(!model.contains("about.label") && !model.contains("subject.label") && !model.contains("askSubject?.label"))
    }

    // MARK: What goes

    @Test func aSourceAtNothingSendsNothing() {
        for one in told {
            for brain in BrainKind.allCases where brain.leavesDevice {
                #expect(one.standing(for: brain, policy: policy(.none)) == .hidden)
                #expect(one.shown(among: [one.item], policy: policy(.none), brain: brain) == nil)
            }
            // Off altogether: no AI at all.
            for brain in BrainKind.allCases {
                #expect(one.standing(for: brain, policy: policy(.full, access: .off)) == .hidden)
                #expect(one.shown(among: [], policy: policy(.full, access: .off), brain: brain) == nil)
            }
        }
    }

    @Test func titleOnlyLeavesOutNotes() throws {
        let dentist = subject(event())
        #expect(dentist.standing(for: .claude, policy: policy(.summary)) == .titleOnly)
        let shown = try #require(dentist.shown(among: [], policy: policy(.summary), brain: .claude))
        #expect(shown.map(\.detail) == [nil])
        let recipe = try #require(AskSubject.recipe(soup).shown(among: [], policy: policy(.summary), brain: .claude))
        #expect(!PromptBuilder.lines(recipe).joined().contains("lentils,") && recipe[0].detail == nil)
        // Apple's on the device sees it whole.
        #expect(dentist.shown(among: [], policy: policy(.summary), brain: .onDevice)?.first?.detail?.contains("blue form") == true)
    }

    @Test func onlyMeNeverLeavesTheDevice() {
        let open = event()
        let mine = [subject(open, onlyMe: ["home"]),
                    .reminder(reminder, onlyMe: OnlyMe(calendars: ["chores"]), sharedWithOthers: [], calendar: calendar)]
        for one in mine {
            #expect(one.hereOnly)
            for brain in BrainKind.allCases where brain.leavesDevice {
                #expect(one.standing(for: brain, policy: policy(.full)) == .hereOnly)
                // Not even when what was read for the question doesn't say so.
                var read = one.item
                read.onlyMe = false
                #expect(one.shown(among: [read], policy: policy(.full), brain: brain) == nil)
            }
            #expect(one.standing(for: .onDevice, policy: policy(.full)) == .all)
        }
        // A fact marked Only me, and a calendar made Only me while the chip was on.
        let fact = MemoryItem(text: "Gran's present is in the loft", origin: .user)
        let marked = OnlyMe(marks: [OnlyMeMark(kind: .fact, itemID: fact.id.uuidString)])
        #expect(AskSubject.fact(fact, onlyMe: marked).standing(for: .claude, policy: policy(.full)) == .hereOnly)
        let before = subject(open)
        #expect(!before.hereOnly)
        #expect(before.marked(OnlyMe(calendars: ["home"]), []).shown(among: [], policy: policy(.full), brain: .claude) == nil)
    }

    @Test func shoppingCollectionsAndAimsStayHere() throws {
        for one in try here() {
            #expect(one.hereOnly)
            for brain in BrainKind.allCases where brain.leavesDevice {
                #expect(one.standing(for: brain, policy: policy(.full)) == .hereOnly)
                #expect(one.shown(among: [], policy: policy(.full), brain: brain) == nil)
            }
            #expect(one.shown(among: [], policy: policy(.none), brain: .onDevice)?.first == one.item)
        }
        // Not offered at all until Michael has said yes: one line in `AskSubject` switches them on.
        #expect(!AskSubject.offersWhatStaysHere)
        for kind in AskSubject.Kind.allCases {
            #expect(AskSubject.isOffered(kind, isChild: false) == !kind.staysHere)
            #expect(AskSubject.isOffered(kind, isChild: true) == [.event, .reminder, .recipe].contains(kind))
        }
    }

    @Test func anAimNamesNobody() throws {
        let item = AskSubject.aim(try aim()).item
        #expect(item.title == "Family aim: Walk by the river" && item.when == "by 2027-02-01")
        #expect(item.detail == "done 1 of 10 times, all together")
    }

    @Test func aCollectionItemHasNoPrice() {
        var item = things.items[0]
        item.bought = BoughtMark(on: now)
        item.note = "Saw it for £9"
        let line = PromptBuilder.lines([AskSubject.collectionItem(item, in: things).item]).joined()
        #expect(line.contains("Copper robot") && line.contains("FS-53") && line.contains("Tin robots"))
        for word in ["1299", "12.99", "£", "Percy", "ought"] { #expect(!line.contains(word), "\(word)") }
    }

    /// What the chip promises is what goes, for every AI at every level.
    @Test func theWordsMatchWhatGoes() {
        for one in told + [subject(event(), onlyMe: ["home"])] {
            for brain in BrainKind.allCases {
                for level in [CloudVisibility.none, .summary, .full] {
                    let policy = policy(level), standing = one.standing(for: brain, policy: policy)
                    let sent = one.shown(among: [one.item], policy: policy, brain: brain)?.first
                    switch standing {
                    case .all: #expect(sent == one.item)
                    case .titleOnly: #expect(sent?.title == one.item.title && sent?.detail == nil && one.item.detail != nil)
                    case .hereOnly, .hidden: #expect(sent == nil)
                    }
                }
            }
        }
        let dentist = subject(event())
        #expect(AskSubjectWords.line(dentist, .all, brain: .claude, hasApple: true) == "Claude will see all of it")
        #expect(AskSubjectWords.line(dentist, .titleOnly, brain: .claude, hasApple: true) == "Claude will see its title and time, not its notes")
        #expect(AskSubjectWords.line(dentist, .hereOnly, brain: .claude, hasApple: true) == "Only Apple's AI on this device can be asked about this")
        #expect(AskSubjectWords.line(dentist, .hereOnly, brain: .claude, hasApple: false) == AskSubjectWords.needsApple)
        #expect(AskSubjectWords.line(dentist, .hidden, brain: .claude, hasApple: true) == "Claude can't see your calendar.")
        #expect(AskSubjectWords.notTold(.event, brain: .claude) == "I haven't told Claude what this is, because it can't see your calendar.")
    }

    /// One just read takes its place, first and once, and the rest follows as it would have.
    @Test func theFreshOneGoesFirstAndOnce() throws {
        let dentist = subject(event())
        var fresh = dentist.item
        fresh.when = "Fri 8 Jan 16:00 to 16:30"
        let other = ContextItem(id: "other", source: .calendar, title: "Swimming")
        let shown = try #require(dentist.shown(among: [other, fresh], policy: policy(.full), brain: .claude))
        #expect(shown.map(\.id) == ["event-Dentist", "other"] && shown[0].when == fresh.when)
        // And a small model's window keeps it, however much else there is.
        let many = [dentist.item] + (0..<50).map { ContextItem(id: "x\($0)", source: .calendar, title: "Swimming") }
        #expect(ContextShare.fit(many, limit: 5, keeping: [dentist.item.id]).first?.id == dentist.item.id)
    }

    // MARK: What is meant

    @Test func itMeansTheThing() {
        let dentist = subject(event())
        #expect(dentist.isMeant(by: "What should I bring?", isFirst: true))
        for words in ["Move it to 4", "Who's going to that?", "How do I get there?", "What's its address?", "Tell me about this"] {
            #expect(dentist.isMeant(by: words, isFirst: false), "\(words)")
        }
        for words in ["What's on tomorrow?", "Is there anything on Saturday?", "What time is it?", "Is it going to rain?", "Bitter lemon cake"] {
            #expect(!dentist.isMeant(by: words, isFirst: false), "\(words)")
        }
    }

    @Test func anotherThingNamedIsNotIt() {
        let dentist = subject(event())
        let others = ["Dentist", "Swimming lesson", "Choir"]
        #expect(!dentist.isMeant(by: "When is the swimming lesson, and who takes them?", isFirst: false, others: others))
        #expect(!dentist.isMeant(by: "Move choir, it clashes", isFirst: false, others: others))
        #expect(dentist.isMeant(by: "Is this dentist the one in town?", isFirst: false, others: others))
        // A name inside another word isn't it.
        #expect(dentist.isMeant(by: "Will the choirmaster be there?", isFirst: false, others: others))
    }

    // MARK: Other people's words

    @Test func othersWordsMakeChangesWait() throws {
        let cookery = Recipe(title: "Plum cake", source: .book)
        for one in [subject(event(), shared: ["home"]), subject(event(fromOthers: true)), .recipe(cookery)] {
            #expect(one.item.fromOthers)
            // What was read for the question may not say so, and it still counts.
            var read = one.item
            read.fromOthers = false
            let shown = try #require(one.shown(among: [read], policy: policy(.full), brain: .onDevice))
            let reply = BrainReply(reply: "", actions: [ProposedAction(tool: "calendar.update", arguments: ["eventID": one.item.id, "title": "New"])])
            let tagged = MailRule.actions(in: reply, shown: shown)
            #expect(tagged.allSatisfy { $0.fromOthers })
            var open = policy(.full)
            open.set(Grant(access: .readWrite, cloudVisibility: .full, approvals: ["calendar.update": .allowAndTell]), for: .calendar)
            guard case .needsConfirmation = ActionValidator.decide(tagged[0], policy: open, from: .onDeviceBrain) else {
                Issue.record("A change after someone else's words didn't wait")
                continue
            }
        }
        #expect(!subject(event()).item.fromOthers)
    }

    /// The same words as the meal plan and recipe book are shown in, so nothing more is said of one tapped.
    @Test func aRecipeIsSaidAsTheBookSaysIt() throws {
        var book = MealBook()
        book.recipes = [soup]
        let listed = try #require(MealBrief.items(book, profiles: ProfileBook(), level: .full, now: now, calendar: calendar).first)
        let asked = AskSubject.recipe(soup).item
        #expect(asked.title == listed.title && asked.detail == listed.detail && asked.id == "this-recipe")
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(path), encoding: .utf8)
    }
}
