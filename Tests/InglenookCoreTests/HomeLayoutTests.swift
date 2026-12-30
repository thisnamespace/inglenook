import Foundation
import Testing
@testable import InglenookCore

// Home as its owner arranged it: the order, what is taken off, what stays when empty, and what shows whatever
// is hidden. Every name and date is invented (rule 7).

@Suite("Home, arranged")
struct HomeLayoutTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()
    /// 10:00 on Tuesday 12 January 2027.
    private var now: Date { at(10) }
    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: 12, hour: hour, minute: minute)) ?? .distantPast
    }

    private func back(_ json: String) throws -> HomeLayout { try JSONDecoder().decode(HomeLayout.self, from: Data(json.utf8)) }
    private func reopened(_ layout: HomeLayout) throws -> HomeLayout {
        try JSONDecoder().decode(HomeLayout.self, from: JSONEncoder().encode(layout))
    }

    // MARK: The order

    @Test("Home starts in its own order, with everything on it")
    func standard() {
        let home = HomeLayout.standard
        #expect(home.shown == HomePart.allCases)
        #expect(home.shown.prefix(5) == [.week, .checkIns, .today, .coming, .toDos])
        #expect(home.removed.isEmpty && home.listings.isEmpty)
        #expect(HomePart.allCases.filter(\.isTile).map(\.rawValue) == HouseFeature.allCases.map(\.rawValue))
        #expect(HouseFeature.allCases.allSatisfy { HomePart($0).feature == $0 })
    }

    @Test("A part moves to the place it is given, and the rest close up")
    func moves() throws {
        var home = HomeLayout.standard
        home.move(.toDos, to: 0)
        #expect(home.shown.prefix(5) == [.toDos, .week, .checkIns, .today, .coming])
        home.move(.toDos, to: 1)
        #expect(home.shown.prefix(3) == [.week, .toDos, .checkIns])
        #expect(try reopened(home) == home)
        // As a list's drag gives it: the place is counted before the row is lifted.
        home.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(home.shown.prefix(3) == [.toDos, .checkIns, .week])
        // Out of range is the end, and a place that isn't there changes nothing.
        home.move(.toDos, to: 99)
        #expect(home.shown.last == .toDos)
        let before = home
        home.move(fromOffsets: IndexSet(integer: 40), toOffset: 0)
        #expect(home == before && Set(home.shown) == Set(HomePart.allCases))
    }

    @Test("Several rows dragged together stay together")
    func movesSeveral() {
        var home = HomeLayout.standard
        home.move(fromOffsets: IndexSet([0, 2]), toOffset: 5)
        #expect(home.shown.prefix(5) == [.checkIns, .coming, .toDos, .week, .today])
    }

    @Test("A move counts only the rows in the list, and leaves the rest where they are")
    func movesAmongThoseInUse() {
        var home = HomeLayout.standard
        let unseen: Set<HomePart> = [.checkIns, .coming]
        // The list is week, today, to-dos: the last of them to the top.
        home.move(.toDos, to: 0, leaving: unseen)
        #expect(home.shown.prefix(5) == [.toDos, .checkIns, .week, .coming, .today])
        home.move(.checkIns, to: 0, leaving: unseen)
        #expect(home.shown.first == .toDos)
    }

    @Test("Only what someone has a hand with is on home, and what they kept there")
    func onlyWhatIsUsed() {
        var home = HomeLayout.standard
        let everything = Set(HomePart.allCases), meals = WhatIUse([.meals])
        #expect(home.drawn(with: everything, using: meals) == [.meals, .shopping])
        home.pin(.house, true)
        #expect(home.drawn(with: everything, using: meals) == [.meals, .shopping, .house])
        // New, with nothing in anything: a tile for each thing chosen, and no other.
        #expect(HomeLayout.standard.drawn(with: [.today], using: WhatIUse([.days, .money])) == [.today, .bills, .money])
        #expect(HomeLayout.standard.drawn(with: everything, using: .everything) == everything)
    }

    @Test("Moved and moved back, it is home as it starts")
    func movedBack() {
        var home = HomeLayout.standard
        home.move(.week, to: 3)
        #expect(home != .standard)
        home.move(.week, to: 0)
        #expect(home == .standard)
    }

    // MARK: Taking off and putting back

    @Test("A part taken off goes to More to add, and comes back where it was")
    func hides() throws {
        var home = HomeLayout.standard
        home.hide(.meals)
        home.hide(.checkIns)
        #expect(!home.isShown(.meals) && !home.shown.contains(.meals))
        #expect(home.removed == [.checkIns, .meals])
        #expect(try reopened(home) == home)
        // Moving the rest leaves its place alone.
        home.move(.today, to: 0)
        #expect(home.shown.prefix(3) == [.today, .week, .coming])
        home.show(.checkIns)
        #expect(home.shown.prefix(4) == [.today, .checkIns, .week, .coming])
        home.show(.meals)
        #expect(home.removed.isEmpty)
        #expect(home.shown.firstIndex(of: .meals).map { home.shown[$0 + 1] } == .shopping)
    }

    @Test("A tile kept on home shows when it is empty. A card shows once it has something, and the day needs no keeping")
    func pins() throws {
        var home = HomeLayout.standard
        let something: Set<HomePart> = [.today, .bills]
        #expect(home.drawn(with: something) == [.today, .bills])
        home.pin(.gifts, true)
        home.pin(.today, true)
        #expect(home.isPinned(.gifts) && !home.isPinned(.today))
        home.pin(.toDos, true)
        #expect(home.kept == [.gifts, .toDos] && home.keptAboveToday.isEmpty)
        #expect(home.drawn(with: something) == [.today, .bills, .gifts])
        #expect(home.drawn(with: [.toDos, .bills]) == [.toDos, .bills, .gifts])
        home.move(.toDos, to: 0)
        #expect(home.keptAboveToday == [.toDos])
        home.move(.toDos, to: 4)
        home.pin(.toDos, false)
        #expect(try reopened(home) == home)
        // Off home is off home, kept or not, and it is still kept when it comes back.
        home.hide(.gifts)
        #expect(home.drawn(with: something) == [.today, .bills])
        home.show(.gifts)
        #expect(home.isPinned(.gifts))
        home.pin(.gifts, false)
        #expect(home == .standard)
        #expect(HouseFeature.allCases.allSatisfy { !$0.firstTap.isEmpty })
    }

    @Test("Adding an empty tile keeps it on home, so that adding it shows it")
    func adds() {
        var home = HomeLayout.standard
        for part in [HomePart.gifts, .bills, .visitors] { home.hide(part) }
        home.add(.gifts, isEmpty: true)
        home.add(.bills, isEmpty: false)
        home.add(.visitors, isEmpty: true)
        #expect(home.removed.isEmpty)
        #expect(home.isPinned(.gifts) && !home.isPinned(.bills) && !home.isPinned(.visitors))
    }

    @Test("With nothing in any tile the first four show, less any taken off")
    func starters() {
        var home = HomeLayout.standard
        #expect(home.drawn(with: [.today]) == [.today, .meals, .shopping, .bills, .chores])
        // Another doesn't come up in its place.
        home.hide(.shopping)
        #expect(home.drawn(with: [.today]) == [.today, .meals, .bills, .chores])
        // One that has something, though off home, means home isn't new.
        #expect(home.drawn(with: [.today, .shopping]) == [.today])
    }

    @Test("Reset is home as it starts")
    func resets() {
        var vault = Vault.fresh
        vault.homeLayout.move(.support, to: 0)
        vault.homeLayout.hide(.week)
        vault.homeLayout.pin(.meals, true)
        #expect(vault.homeLayout.listings.count == 3)
        #expect(vault.homeLayout.listings[1] == "Not on home: The week")
        #expect(vault.homeLayout.listings[2] == "Always on home: Meals")
        vault.homeLayout = .standard
        #expect(vault == .fresh)
    }

    // MARK: Newer, older and damaged

    @Test("A part from a newer version keeps its place, unseen, through this one")
    func unknownParts() throws {
        var home = try back(#"{"order":["toDos","aquarium","week"],"hidden":["fireworks","meals"],"pinned":["aquarium"]}"#)
        #expect(home.shown.count == HomePart.allCases.count - 1 && !home.isShown(.meals))
        #expect(home.shown.first == .toDos)
        home.move(.today, to: 0)
        let kept = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(home)) as? [String: Any])
        #expect((kept["order"] as? [String])?.contains("aquarium") == true)
        #expect(kept["hidden"] as? [String] == ["fireworks", "meals"])
        #expect(kept["pinned"] as? [String] == ["aquarium"])
    }

    @Test("A part added since goes after the one it follows, and is shown")
    func newParts() throws {
        // As saved by a version with no visitors, check-ins or week.
        let home = try back(#"{"order":["toDos","today","coming","movement","meals","shopping"],"hidden":["today"]}"#)
        #expect(home.isShown(.visitors) && home.isShown(.checkIns) && home.isShown(.week))
        // The week, first of all, is first. Visitors are under the to-dos, wherever those went.
        #expect(home.parts.prefix(7) == [.week, .checkIns, .toDos, .visitors, .house, .aims, .today])
        #expect(home.shown.suffix(7) == [.bills, .money, .chores, .daysOut, .collections, .gifts, .support])
        #expect(Set(home.parts).count == HomePart.allCases.count)
    }

    @Test("What can't be read is as home starts, and the rest is kept")
    func damaged() throws {
        #expect(try back("{}") == .standard)
        let part = try back(#"{"order":7,"hidden":["bills"],"pinned":{"a":1}}"#)
        #expect(part.removed == [.bills] && part.parts == HomePart.allCases)
        #expect(try back(#"{"order":["week","week","toDos","week"]}"#).parts.count == HomePart.allCases.count)
    }

    @Test("An older vault opens with home as it starts, and one that can't be read doesn't stop it opening")
    func olderVault() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Vault.fresh)) as? [String: Any])
        json["homeLayout"] = nil
        func opened() throws -> Vault { try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)) }
        #expect(try opened().homeLayout == .standard)
        json["homeLayout"] = "later"
        #expect(try opened().homeLayout == .standard)
    }

    @Test("It stays on this device: a copy doesn't carry it, a restore doesn't change it, and it is no part of keeping devices in step")
    func thisDeviceOnly() throws {
        var vault = Vault.fresh
        vault.homeLayout.hide(.gifts)
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).homeLayout == vault.homeLayout)
        #expect(vault.forAnotherDevice().homeLayout == .standard)
        #expect(vault.restoring(.fresh).homeLayout == vault.homeLayout)
        #expect(!OwnDeviceSection.allCases.map(\.rawValue).contains("homeLayout"))
    }

    // MARK: What is drawn, and where

    private let full = Set(HomePart.allCases)

    @Test("In one column: the parts in order, what is asked now and then after the to-dos, the tiles together")
    func oneColumn() {
        let tiles: [HomePart] = [.meals, .shopping, .bills, .money, .chores, .daysOut, .collections, .gifts]
        #expect(HomeLayout.standard.blocks(drawn: full) == [
            .part(.week), .part(.checkIns), .part(.today), .part(.coming), .part(.toDos), .asides, .part(.visitors), .part(.house), .part(.aims), .part(.movement),
            .tiles(0, tiles, headed: true), .part(.support),
        ])
    }

    @Test("A tile moved up stands by itself, and the heading stays with the rest")
    func aloneTile() {
        var home = HomeLayout.standard
        home.move(.shopping, to: 0)
        let blocks = home.blocks(drawn: full)
        #expect(blocks.first == .tiles(0, [.shopping], headed: false))
        #expect(blocks.contains(.tiles(1, [.meals, .bills, .money, .chores, .daysOut, .collections, .gifts], headed: true)))
        // A part with nothing to show doesn't part two tiles.
        home.move(.meals, to: 2)
        #expect(home.shown.prefix(3) == [.shopping, .week, .meals])
        let quiet = home.blocks(drawn: [.shopping, .meals, .today])
        #expect(quiet.prefix(2) == [.tiles(0, [.shopping, .meals], headed: true), .part(.week)])
    }

    @Test("With no tile left the heading stays, for All, and what is asked now and then stays with the to-dos hidden")
    func noTiles() {
        var home = HomeLayout.standard
        for part in HomePart.allCases where part.isTile || part == .toDos { home.hide(part) }
        #expect(home.blocks(drawn: home.drawn(with: full)) == [
            .part(.week), .part(.checkIns), .part(.today), .part(.coming), .asides, .part(.visitors), .part(.house), .part(.aims), .part(.movement),
            .tiles(0, [], headed: true), .part(.support),
        ])
        // Everything that can go is gone. The heading and the questions are still there.
        for part in HomePart.allCases { home.hide(part) }
        #expect(home.blocks(drawn: home.drawn(with: full)) == [.asides, .tiles(0, [], headed: true)])
        #expect(home.columns(drawn: []) == HomeColumns(across: [], left: [.asides, .tiles(0, [], headed: true)], right: []))
    }

    @Test("In two columns: the calendar's parts in one, the rest in the other, and the first part's on the left")
    func twoColumns() {
        var home = HomeLayout.standard
        var columns = home.columns(drawn: full)
        #expect(columns.across == [.part(.week), .part(.checkIns)])
        #expect(columns.left == [.part(.today), .part(.coming)])
        #expect(columns.right.first == .part(.toDos) && columns.right.last == .part(.support))
        // The to-dos before today: their column goes to the left.
        home.move(.toDos, to: 2)
        columns = home.columns(drawn: full)
        #expect(columns.left.first == .part(.toDos) && columns.right == [.part(.today), .part(.coming)])
        // The week under today goes down its column, and not across.
        home = .standard
        home.move(.week, to: 2)
        columns = home.columns(drawn: full)
        #expect(columns.across == [.part(.checkIns)])
        #expect(columns.left == [.part(.today), .part(.week), .part(.coming)])
        // A quiet day changes no part's column.
        let quiet = home.columns(drawn: [.today, .week])
        #expect(quiet.left == columns.left && quiet.across == columns.across)
    }

    @Test("With only the calendar's parts on home, or none of them, it is one column")
    func oneOfTwoColumns() {
        var home = HomeLayout.standard
        for part in [HomePart.today, .coming, .week] { home.hide(part) }
        #expect(home.columns(drawn: full.subtracting([.today, .coming, .week])).right.isEmpty)
        home = .standard
        for part in HomePart.allCases where ![.today, .coming, .week].contains(part) { home.hide(part) }
        let columns = home.columns(drawn: [.today, .coming, .week])
        #expect(columns.right.isEmpty && columns.left.prefix(2) == [.part(.today), .part(.coming)])
    }

    // MARK: What can't be hidden

    @Test("The words at the foot of Edit home name each thing that always shows, and none of them is a part")
    func alwaysShown() {
        for words in ["the date", "couldn't be saved", "waiting for your tap", "allergy", "check-in that is asking now"] {
            #expect(HomeLayout.alwaysShown.contains(words))
        }
        let names = HomePart.allCases.map(\.rawValue)
        for never in ["date", "header", "problems", "saveProblem", "waiting", "changes", "allergies"] { #expect(!names.contains(never)) }
    }

    @Test("A change waiting on a to-do that isn't listed goes to the top")
    func waitingChanges() {
        let toDos = (1...7).map { FamilyReminder(id: "r\($0)", title: "Job \($0)", listID: "home") }
        let change = (id: UUID(), action: ProposedAction(tool: "reminders.complete", arguments: ["reminderID": "r2"]))
        let sixth = (id: UUID(), action: ProposedAction(tool: "reminders.complete", arguments: ["reminderID": "r6"]))
        func placed(_ home: HomeLayout) -> StagePlacement.Placed {
            StagePlacement.place([change, sixth], rows: Set(home.toDoRows(toDos).map { .reminder($0.id) }))
        }
        var home = HomeLayout.standard
        #expect(home.toDoRows(toDos).map(\.id) == ["r1", "r2", "r3", "r4", "r5"])
        #expect(placed(home).underRow[.reminder("r2")] == [change.id])
        #expect(placed(home).onTop == [sixth.id])
        home.hide(.toDos)
        #expect(placed(home).onTop == [change.id, sixth.id])
    }

    @Test("A visitor's allergy still shows with visitors off home, and nothing else of them does")
    func allergyWarnings() throws {
        var vault = Vault()
        let robin = Visitor(name: "Robin", kind: .friend, haveIn: [ProfileTag(text: "Oat milk")])
        let gran = Visitor(name: "Gran", kind: .grandparent, allergies: [ProfileTag(text: "nuts")])
        vault.visitors = VisitorBook(people: [robin, gran])
        try vault.visitors.coming(robin.id, on: "2027-01-13", now: now, calendar: calendar)
        guard case .ready(let first)? = vault.visitCard(events: [], now: now, calendar: calendar) else {
            Issue.record("No card for Robin")
            return
        }
        #expect(first.visitor.name == "Robin" && !first.hasAllergyWarning)
        #expect(vault.visitWarning(now: now, calendar: calendar) == nil)
        // Gran comes after Robin, and is the one to say something about.
        let visit = try vault.visitors.coming(gran.id, on: "2027-01-14", now: now, calendar: calendar)
        guard case .ready(let warning)? = vault.visitWarning(now: now, calendar: calendar) else {
            Issue.record("Gran's allergy wasn't said")
            return
        }
        #expect(warning.visitor.name == "Gran" && warning.hasAllergyWarning)
        // Put away by a tap, as on the card.
        vault.putAwayVisit(visit.id)
        #expect(vault.visitWarning(now: now, calendar: calendar) == nil)
    }

    @Test("A check-in asks now from its first ask to its last, until it is answered or put off")
    func askingNow() throws {
        let fish = CheckIn(id: "fish", subject: .own(question: "Have you fed the fish?"), start: 9 * 60, lastAsk: 11 * 60, created: at(0))
        var log = CheckInLog.empty
        func asks(_ time: Date, _ checkIn: CheckIn, end: Date? = nil) -> Bool {
            log.isAsking(checkIn, lastEventEnd: end, now: time, calendar: calendar)
        }
        #expect(!asks(at(8, 59), fish) && asks(at(9), fish) && asks(at(10), fish) && !asks(at(11, 1), fish))
        // One that waits for the day's last event.
        var evening = CheckIn(id: "bag", subject: .own(question: "Is the bag packed?"), start: 9 * 60, lastAsk: 20 * 60, created: at(0),
                              afterLastEvent: true)
        #expect(!asks(at(10), evening, end: at(17)) && asks(at(17), evening, end: at(17)))
        evening.weekdays = []
        #expect(!asks(at(18), evening, end: at(17)))
        try log.answer(.later(until: at(10, 30)), for: fish, now: at(10), calendar: calendar)
        #expect(!asks(at(10, 5), fish) && asks(at(10, 30), fish))
        try log.answer(.done(at: at(10, 31)), for: fish, now: at(10, 31), calendar: calendar)
        #expect(!asks(at(10, 40), fish))
    }
}
