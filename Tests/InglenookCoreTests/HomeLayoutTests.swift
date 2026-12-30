import Foundation
import Testing
@testable import InglenookCore

// What a person chose for Home: more, less, always or never for a card, and what shows whatever they chose. Every name
// and date is invented (rule 7).

@Suite("Home, as chosen")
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

    // MARK: Choosing

    @Test("Home starts with nothing chosen, and each choice can be made and undone")
    func chooses() throws {
        var home = HomeLayout.standard
        #expect(home.all.isEmpty && home.listings.isEmpty)
        home.choose(.less, for: .aside(.gifts))
        home.choose(.always, for: .part(.shopping))
        home.choose(.never, for: .part(.aims))
        home.choose(.more, for: .part(.house))
        #expect(home.choice(for: .aside(.gifts)) == .less && home.choice(for: .part(.gifts)) == nil)
        #expect(home.isNever(.aims) && home.asksFor(.shopping) && home.asksFor(.house) && !home.asksFor(.aims))
        #expect(home.all == [.part(.house), .part(.aims), .part(.shopping), .aside(.gifts)])
        #expect(try reopened(home) == home)
        // One choice at a time.
        home.choose(.never, for: .part(.shopping))
        #expect(home.choice(for: .part(.shopping)) == .never && !home.asksFor(.shopping))
        for id in home.all { home.choose(nil, for: id) }
        #expect(home == .standard)
    }

    @Test("What was chosen is listed in plain words")
    func listed() {
        var vault = Vault.fresh
        vault.homeLayout.choose(.always, for: .part(.shopping))
        vault.homeLayout.choose(.never, for: .part(.aims))
        vault.homeLayout.choose(.never, for: .aside(.craft))
        #expect(vault.homeLayout.listings == ["Always show it: Shopping list", "Never on Home: Family aims, How something you made was"])
        vault.homeLayout = .standard
        #expect(vault == .fresh)
    }

    @Test("Every part and card has a name, when it usually shows, and what can be chosen")
    func named() {
        for part in HomePart.allCases {
            #expect(!part.title.isEmpty && !part.usually.isEmpty && !part.choices.isEmpty)
            #expect(HomeCardID(kept: HomeCardID.part(part).kept) == .part(part))
        }
        for aside in HomeAside.allCases {
            #expect(!aside.title.isEmpty)
            #expect(HomeCardID(kept: HomeCardID.aside(aside).kept) == .aside(aside))
        }
        #expect(HouseFeature.allCases.allSatisfy { HomePart($0).feature == $0 && !$0.firstTap.isEmpty })
        #expect(HomeChoice.allCases.allSatisfy { !$0.label.isEmpty && !$0.value.isEmpty && $0.done("The house").contains("The house") })
        // Dinner is a line in the day, so it is there or it isn't.
        #expect(HomePart.meals.choices == [.never])
    }

    // MARK: Newer, older and damaged

    @Test("What was taken off or kept on Home before is never and always now, and the order it had is let go")
    func before() throws {
        let home = try back(#"{"order":["toDos","today","week"],"hidden":["week","gifts"],"pinned":["shopping","gifts"]}"#)
        #expect(home.choice(for: .part(.shopping)) == .always)
        // Off Home was off Home, kept there or not.
        #expect(home.choice(for: .part(.gifts)) == .never)
        #expect(home.all == [.part(.shopping), .part(.gifts)])
    }

    @Test("A choice from a newer version keeps, unseen, through this one")
    func unknownParts() throws {
        var home = try back(#"{"hidden":["fireworks","aims"],"pinned":["aquarium"],"more":["aside-comet"]}"#)
        #expect(home.all == [.part(.aims)])
        home.choose(.less, for: .part(.house))
        let kept = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(home)) as? [String: Any])
        #expect(kept["hidden"] as? [String] == ["aims", "fireworks"])
        #expect(kept["pinned"] as? [String] == ["aquarium"])
        #expect(kept["more"] as? [String] == ["aside-comet"] && kept["less"] as? [String] == ["house"])
    }

    @Test("What can't be read is as Home starts, and the rest is kept")
    func damaged() throws {
        #expect(try back("{}") == .standard)
        #expect(try back(#"{"more":7,"hidden":["bills"],"pinned":{"a":1}}"#).all == [.part(.bills)])
    }

    @Test("An older vault opens with Home as it starts, and one that can't be read doesn't stop it opening")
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
        vault.homeLayout.choose(.never, for: .part(.gifts))
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).homeLayout == vault.homeLayout)
        #expect(vault.forAnotherDevice().homeLayout == .standard)
        #expect(vault.restoring(.fresh).homeLayout == vault.homeLayout)
        #expect(!OwnDeviceSection.allCases.map(\.rawValue).contains("homeLayout"))
    }

    // MARK: What always shows

    @Test("The words at the foot of What Home shows name each thing that always shows, and none of them is a part")
    func alwaysShown() {
        for words in ["the date", "your day", "couldn't be saved", "waiting for your tap", "clash today", "allergy", "medicine", "check-in that is asking now"] {
            #expect(HomeLayout.alwaysShown.contains(words))
        }
        let names = HomePart.allCases.map(\.rawValue)
        for never in ["date", "weather", "today", "week", "header", "problems", "waiting", "changes", "allergies"] { #expect(!names.contains(never)) }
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
        #expect(home.toDoRows(toDos).map(\.id) == ["r1", "r2", "r3"])
        #expect(placed(home).underRow[.reminder("r2")] == [change.id])
        #expect(placed(home).onTop == [sixth.id])
        home.choose(.never, for: .part(.toDos))
        #expect(placed(home).onTop == [change.id, sixth.id])
    }

    @Test("A medicine nobody marked is missed once its last ask has gone, and not once it is done")
    func missedMedicine() throws {
        let tablet = CheckIn(id: "tablet", subject: .own(question: "Tablet?"), start: 8 * 60, lastAsk: 9 * 60, isMedication: true, created: at(0))
        let fish = CheckIn(id: "fish", subject: .own(question: "Fed the fish?"), start: 8 * 60, lastAsk: 9 * 60, created: at(0))
        var log = CheckInLog.empty
        #expect(!log.isMissedMedicine(tablet, now: at(8, 30), calendar: calendar))
        #expect(log.isMissedMedicine(tablet, now: at(9, 30), calendar: calendar))
        #expect(!log.isMissedMedicine(fish, now: at(9, 30), calendar: calendar))
        try log.answer(.done(at: at(9, 40)), for: tablet, now: at(9, 40), calendar: calendar)
        #expect(!log.isMissedMedicine(tablet, now: at(9, 45), calendar: calendar))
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
