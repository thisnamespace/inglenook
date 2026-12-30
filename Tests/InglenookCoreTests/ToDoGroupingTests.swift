import Foundation
import Testing
@testable import InglenookCore

@Suite("To do grouping")
struct ToDoGroupingTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    func reminder(_ id: String, _ title: String, due: String? = nil, timed: Bool = false, list: String = "home",
                  listTitle: String = "Home", person: String? = nil, done: String? = nil) -> FamilyReminder {
        FamilyReminder(id: id, title: title, due: due.map(date), dueHasTime: timed, listID: list, listTitle: listTitle,
                       person: person, isDone: done != nil, completed: done.map(date))
    }

    // Wednesday 9 December 2026, 10:00. Invented family.
    var now: Date { date("2026-12-09T10:00:00Z") }

    var reminders: [FamilyReminder] {
        [
            reminder("a", "Feed the cat", due: "2026-12-09T00:00:00Z", list: "ella", listTitle: "Ella's jobs", person: "Ella"),
            reminder("b", "Book the dentist", due: "2026-12-07T00:00:00Z", list: "sam", listTitle: "Sam's jobs", person: "Sam"),
            reminder("c", "Ring school", due: "2026-12-09T09:00:00Z", timed: true, list: "sam", listTitle: "Sam's jobs", person: "Sam"),
            reminder("d", "Collect parcel", due: "2026-12-09T17:00:00Z", timed: true),
            reminder("e", "Bins out", due: "2026-12-15T00:00:00Z", list: "chores", listTitle: "Chores"),
            reminder("f", "Renew passport", due: "2027-02-01T00:00:00Z", list: "sam", listTitle: "Sam's jobs", person: "Sam"),
            reminder("g", "Buy stamps"),
            reminder("h", "Water plants", due: "2026-12-09T00:00:00Z", list: "ella", listTitle: "Ella's jobs", person: "Ella",
                     done: "2026-12-09T08:30:00Z"),
            reminder("i", "Old job", due: "2026-12-01T00:00:00Z", done: "2026-12-01T12:00:00Z")
        ]
    }

    var board: ToDoBoard { ToDoBoardBuilder.build(now: now, reminders: reminders, calendar: utc) }

    func titles(_ group: ToDoGroup) -> [String] { group.items.map(\.title) }

    @Test func byDueDateIsTheBoardsOwnSections() {
        let groups = ToDoBoardBuilder.groups(of: board, by: .dueDate, people: ["Ella", "Sam"])
        #expect(groups.map(\.title) == ["Overdue", "Today", "Next 7 days", "Later", "No date", "Done today"])
        #expect(groups.map(\.id) == board.sections.map(\.id))
        #expect(groups.map(\.items) == board.sections.map(\.items))
    }

    @Test func byPersonFollowsTheFamilysOrderThenEveryoneThenDone() {
        let groups = ToDoBoardBuilder.groups(of: board, by: .person, people: ["Ella", "Sam"])
        #expect(groups.map(\.title) == ["Ella", "Sam", "Everyone", "Done today"])
        #expect(titles(groups[0]) == ["Feed the cat"])
        // Overdue first, then by date.
        #expect(titles(groups[1]) == ["Book the dentist", "Ring school", "Renew passport"])
        // What has no date comes last.
        #expect(titles(groups[2]) == ["Collect parcel", "Bins out", "Buy stamps"])
        // Ticked off today is in its own section, not under Ella.
        #expect(titles(groups[3]) == ["Water plants"])
    }

    @Test func aPersonTheFamilyListDoesNotNameStillGetsASection() {
        let groups = ToDoBoardBuilder.groups(of: board, by: .person, people: ["Sam"])
        #expect(groups.map(\.title) == ["Sam", "Ella", "Everyone", "Done today"])
    }

    @Test func aNameIsOnePersonWhateverItsCapitals() {
        let mixed = [
            reminder("a", "Feed the cat", person: "Percy"),
            reminder("b", "Walk the dog", person: "percy")
        ]
        let board = ToDoBoardBuilder.build(now: now, reminders: mixed, calendar: utc)
        let groups = ToDoBoardBuilder.groups(of: board, by: .person, people: ["Percy", "PERCY"])
        #expect(groups.map(\.title) == ["Percy"])
        #expect(groups[0].items.count == 2)
    }

    @Test func byListIsInAlphabeticalOrderAndNamesWhoseListItIs() {
        let groups = ToDoBoardBuilder.groups(of: board, by: .list)
        #expect(groups.map(\.title) == ["Chores", "Ella's jobs", "Home", "Sam's jobs", "Done today"])
        #expect(titles(groups[2]) == ["Collect parcel", "Buy stamps"])
        #expect(titles(groups[3]) == ["Book the dentist", "Ring school", "Renew passport"])
    }

    @Test func listsWithTheSameNameStayApartAndAListWithNoNameSaysSo() {
        let same = [
            reminder("a", "Post the card", list: "one", listTitle: "Family"),
            reminder("b", "Buy stamps", list: "two", listTitle: "Family"),
            reminder("c", "Ring the plumber", list: "three", listTitle: "")
        ]
        let board = ToDoBoardBuilder.build(now: now, reminders: same, calendar: utc)
        let groups = ToDoBoardBuilder.groups(of: board, by: .list)
        #expect(groups.map(\.title) == ["Family", "Family", "Untitled list"])
        #expect(groups.map(\.id) == ["list:one", "list:two", "list:three"])
        #expect(Set(groups.map(\.id)).count == 3)
    }

    @Test func everyReminderOnTheBoardIsInExactlyOneSection() {
        for grouping in ToDoGrouping.allCases {
            let groups = ToDoBoardBuilder.groups(of: board, by: grouping, people: ["Ella", "Sam"])
            #expect(groups.flatMap(\.items).map(\.id).sorted() == board.sections.flatMap(\.items).map(\.id).sorted())
            #expect(Set(groups.map(\.id)).count == groups.count)
            #expect(groups.allSatisfy { !$0.items.isEmpty })
        }
    }

    @Test func aFilteredBoardGroupsOnlyWhatItShows() {
        let sams = ToDoBoardBuilder.build(now: now, reminders: reminders, person: "Sam", calendar: utc)
        #expect(ToDoBoardBuilder.groups(of: sams, by: .person, people: ["Ella", "Sam"]).map(\.title) == ["Sam"])
        #expect(ToDoBoardBuilder.groups(of: ToDoBoard(sections: []), by: .list).isEmpty)
    }

    // MARK: The choice, kept in the vault

    @Test func aNewInstallAndAnOlderVaultGroupByDueDate() throws {
        #expect(AppSettings.standard.toDoGrouping == .dueDate)
        let older = try JSONDecoder().decode(Vault.self, from: Data(#"{"version":1,"app":{"setupHidden":true}}"#.utf8))
        #expect(older.app.toDoGrouping == .dueDate)
        #expect(older.app.setupHidden)
    }

    @Test func aChoiceThisBuildCannotReadFallsBackToDueDate() throws {
        for unreadable in [#""byColour""#, "7", "null", #"{"by":"person"}"#] {
            let data = Data(#"{"version":1,"app":{"toDoGrouping":\#(unreadable),"welcomeSeen":true}}"#.utf8)
            let read = try JSONDecoder().decode(Vault.self, from: data)
            #expect(read.app.toDoGrouping == .dueDate)
            #expect(read.app.welcomeSeen)
        }
    }

    @Test func theChoiceSurvivesTheVault() throws {
        var vault = Vault.fresh
        vault.app.toDoGrouping = .person
        let read = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(read.app.toDoGrouping == .person)
        #expect(read.app == vault.app)
    }

    @Test("A list's header names whose it is, unless its title already does")
    func listLabelLeavesOutARepeatedName() {
        #expect(ToDoBoardBuilder.listLabel(title: "Chores", person: "Sam") == "Chores (Sam)")
        #expect(ToDoBoardBuilder.listLabel(title: "Sam's jobs", person: "Sam") == "Sam's jobs")
        #expect(ToDoBoardBuilder.listLabel(title: "SAM", person: "Sam") == "SAM")
        #expect(ToDoBoardBuilder.listLabel(title: "Home", person: nil) == "Home")
    }

    @Test("Show offers All, then Me for the owner, then the others")
    func showOffersMeForTheOwner() {
        let choices = ToDoBoardBuilder.showChoices(people: ["Ella", "Sam"], reminders: reminders, owner: "sam")
        #expect(choices.map(\.label) == ["All", "Me", "Ella", "Everyone"])
        #expect(choices.map(\.person) == [nil, "Sam", "Ella", "Everyone"])
    }

    @Test("Me shows the owner's reminders and no one else's")
    func meShowsTheOwnersReminders() throws {
        let choices = ToDoBoardBuilder.showChoices(people: ["Ella", "Sam"], reminders: reminders, owner: "Sam")
        let me = try #require(choices.first { $0.label == ToDoBoardBuilder.me })
        let board = ToDoBoardBuilder.build(now: now, reminders: reminders, person: me.person, calendar: utc)
        let shown = board.sections.flatMap(\.items)
        #expect(Set(shown.map(\.id)) == ["b", "c", "f"])
        // Only a filter on this screen: All still has everything.
        let all = ToDoBoardBuilder.build(now: now, reminders: reminders, person: choices[0].person, calendar: utc)
        #expect(all.sections.flatMap(\.items).contains { $0.person == "Ella" })
    }

    @Test("With no owner, or an owner with no list, Show has no Me")
    func showHasNoMeWithoutAnOwnersList() {
        let none = ToDoBoardBuilder.showChoices(people: ["Ella", "Sam"], reminders: reminders, owner: nil)
        #expect(none.map(\.label) == ["All", "Ella", "Sam", "Everyone"])
        let other = ToDoBoardBuilder.showChoices(people: ["Ella", "Sam"], reminders: reminders, owner: "Percy")
        #expect(other.map(\.label) == ["All", "Ella", "Sam", "Everyone"])
        // The profile Inglenook starts as "Me" is no one's list, and the untagged lists are not the owner's.
        let placeholder = ToDoBoardBuilder.showChoices(people: ["Ella", "Sam"], reminders: reminders, owner: "Everyone")
        #expect(placeholder.map(\.label) == ["All", "Ella", "Sam", "Everyone"])
    }

    @Test("Someone else called Me keeps the word, and the owner keeps their name")
    func someoneElseCalledMeKeepsTheWord() {
        let theirs = reminders + [reminder("z", "Walk the dog", list: "me", listTitle: "Jobs", person: "Me")]
        let choices = ToDoBoardBuilder.showChoices(people: ["Ella", "Me", "Sam"], reminders: theirs, owner: "Sam")
        #expect(choices.map(\.label) == ["All", "Ella", "Me", "Sam", "Everyone"])
        #expect(choices.map(\.person) == [nil, "Ella", "Me", "Sam", "Everyone"])
    }

    @Test("Show has nothing to offer when everything is one person's")
    func showIsEmptyWithOnePerson() {
        let sams = reminders.filter { $0.person == "Sam" }
        #expect(ToDoBoardBuilder.showChoices(people: ["Sam"], reminders: sams, owner: "Sam").isEmpty)
    }
}
