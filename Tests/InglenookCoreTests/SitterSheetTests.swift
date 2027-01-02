import Foundation
import Testing
@testable import InglenookCore

/// The sitter's sheet: what is on it, what never is, and that nothing else can be reached from it. Invented children.
@Suite("Sitter's sheet")
struct SitterSheetTests {
    static let calendar = DayDetailsTests.calendar
    static let now = MailDatesTests.date(2027, 1, 14, 18)

    static let juno = FamilyProfile(name: "Juno", stage: .child, birthMonth: 5, birthYear: 2020, allergies: [ProfileTag(text: "nuts"), ProfileTag(text: "eggs")],
                                    food: [ProfileTag(text: "vegetarian")], likes: [ProfileTag(text: "dinosaurs")], dislikes: [ProfileTag(text: "the dark")],
                                    memberships: [ProfileTag(text: "CANARY-CLUB")], notes: "CANARY-NOTE")
    static let ella = FamilyProfile(name: "Ella", stage: .child)
    static let robin = FamilyProfile(name: "Robin", likes: [ProfileTag(text: "CANARY-ADULT")])

    static func sheet() throws -> SitterSheet {
        var sheet = SitterSheet(calls: [try #require(SitterCall(name: "Robin", number: "07700 900123"))])
        sheet.set(SitterNotes(bedtime: "19:30, bath and two stories", meals: "Tea at 17:00"), for: juno.id)
        sheet.setNote("The back door sticks.")
        return sheet
    }

    /// A bedtime on the child's own page isn't asked for again, and what is typed for the sitter says more.
    @Test func aBedtimeAlreadySaidIsUsed() throws {
        var juno = Self.juno
        juno.bedtime = 19 * 60 + 5
        let bare = SitterPage(sheet: .empty, profiles: [juno], now: Self.now, calendar: Self.calendar)
        #expect(bare.text.contains("Bedtime: 19:05"))
        let typed = SitterPage(sheet: try Self.sheet(), profiles: [juno], now: Self.now, calendar: Self.calendar)
        #expect(typed.text.contains("Bedtime: 19:30, bath and two stories") && !typed.text.contains("19:05"))
    }

    @Test func itIsMadeFromTheProfilesAndAFewLines() throws {
        let page = SitterPage(sheet: try Self.sheet(), profiles: [Self.robin, Self.juno], now: Self.now, calendar: Self.calendar)
        #expect(page.text == """
            Who to call
            Robin: 07700 900123
            In an emergency, call 999.

            Juno, 6
            Allergic to: nuts, eggs
            Meals and snacks: Tea at 17:00
            Food: vegetarian
            Bedtime: 19:30, bath and two stories
            Likes: dinosaurs
            Doesn't like: the dark

            Anything else
            The back door sticks.
            """)
        #expect(page.parts[1].lines[0].isWarning)
        // Not the profile's own notes, a membership or an adult.
        #expect(!page.text.contains("CANARY"))
    }

    /// Silence about an allergy could be taken for an all-clear, so there never is any.
    @Test func itNeverSaysNothingAboutAllergies() {
        var known = Self.ella
        known.noKnownAllergies = true
        let none = SitterPage(sheet: .empty, profiles: [Self.ella], now: Self.now, calendar: Self.calendar)
        let said = SitterPage(sheet: .empty, profiles: [known], now: Self.now, calendar: Self.calendar)
        #expect(none.text.contains("Allergies: None written down. Ask us before giving anything new.") && none.parts[1].lines[0].isWarning)
        #expect(said.text.contains("Allergies: None known") && !said.parts[1].lines[0].isWarning)
        #expect(SitterPage(sheet: .empty, profiles: [], now: Self.now, calendar: Self.calendar).text.contains("999"))
    }

    @Test func anAllergyAddedTodayIsOnItTonight() throws {
        var changed = Self.juno
        changed.setTags([ProfileTag(text: "sesame")], for: .allergies)
        let page = SitterPage(sheet: try Self.sheet(), profiles: [changed], now: Self.now, calendar: Self.calendar)
        #expect(page.text.contains("Allergic to: sesame"))
    }

    @Test func whatIsTypedIsKeptToItsLengthAndGoesWithTheChild() throws {
        var sheet = try Self.sheet()
        sheet.set(SitterNotes(bedtime: String(repeating: "a", count: 500)), for: Self.ella.id)
        #expect(sheet.notes(for: Self.ella.id).bedtime.count == SitterNotes.longest)
        sheet.forget(person: Self.ella.id)
        #expect(sheet.notes(for: Self.ella.id) == SitterNotes() && sheet.children.count == 1)
        #expect(SitterCall(name: "", number: "07700 900123") == nil && SitterCall(name: "Robin", number: "ask") == nil)
        for index in 0..<10 { if let call = SitterCall(name: "Friend \(index)", number: "07700 90012\(index)") { sheet.add(call) } }
        #expect(sheet.calls.count == SitterSheet.mostCalls)
    }

    @Test func theVaultKeepsItAndACopyCarriesIt() throws {
        var vault = Vault()
        vault.daysThatMatter.sitter = try Self.sheet()
        let data = try JSONEncoder().encode(vault)
        let opened = try JSONDecoder().decode(Vault.self, from: data)
        #expect(opened.daysThatMatter.sitter == vault.daysThatMatter.sitter)
        #expect(vault.forAnotherDevice().daysThatMatter.sitter == vault.daysThatMatter.sitter)
        #expect(Vault.fresh.daysThatMatter.sitter == .empty)
        // Nothing of it is outside the lock.
        vault.policy.set(Grant(access: .read), for: .calendar)
        vault.briefing = BriefingSettings(level: .details)
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        #expect(!outside.contains("07700") && !outside.contains("bath"))
    }

    @Test func aBabysitterComingTodayBringsItToHome() {
        let sitter = Visitor(name: "Ottilie", kind: .babysitter), gran = Visitor(name: "Gran", kind: .grandparent)
        var vault = Vault()
        vault.visitors = VisitorBook(people: [sitter, gran], visits: [Visit(visitorID: gran.id, day: "2027-01-14"), Visit(visitorID: sitter.id, day: "2027-01-15")])
        #expect(vault.sitterToday(now: Self.now, calendar: Self.calendar) == nil)
        #expect(vault.sitterToday(now: Self.now.addingTimeInterval(86_400), calendar: Self.calendar)?.name == "Ottilie")
    }

    /// The sheet takes the place of the whole app, has one button, and that button asks once and then locks. Read from the source, since a
    /// way through would look right on the screen.
    @Test func nothingElseCanBeReachedFromIt() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Shared"])
        let root = try #require(files.first { $0.path.hasSuffix("/InglenookApp.swift") }).source
        #expect(root.contains("if let page = model.dayDesk.sitter {\n                SitterOnlyView(page: page)\n            } else {\n                unlocked()"))
        let views = try #require(files.first { $0.path.hasSuffix("/SitterViews.swift") }).source
        let only = try #require(views.components(separatedBy: "struct SitterOnlyView").last?.components(separatedBy: "enum SitterPrinter").first)
        // Finished, and the two answers to "Lock Inglenook?".
        #expect(only.components(separatedBy: "Button(").count == 4 && only.components(separatedBy: "model.endSitter()").count == 2)
        for way in ["NavigationLink", ".sheet(", "Link(", "openURL", "TextField", "ShareLink", "contextMenu", "TabView"] { #expect(!only.contains(way), "\(way)") }
        let model = try #require(files.first { $0.path.hasSuffix("/AppModel+DaysThatMatter.swift") }).source
        let end = try #require(model.components(separatedBy: "func endSitter()").last)
        let locks = try #require(end.range(of: "lockNow()")), clears = try #require(end.range(of: "dayDesk.sitter = nil"))
        #expect(locks.lowerBound < clears.lowerBound)
        // Only these two put it up and take it down, but for the lock itself.
        let sets = files.filter { $0.source.contains("dayDesk.sitter =") }.map { URL(fileURLWithPath: $0.path).lastPathComponent }
        #expect(sets == ["AppModel+DaysThatMatter.swift"])
    }
}
