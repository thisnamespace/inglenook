import Foundation
@testable import InglenookCore
import Testing

/// "Ask AI to build it" for a bill or renewal. Everything here is invented.
@Suite("Ask AI to build a bill") struct BillBuildTests {
    static let now = Date(timeIntervalSince1970: 1_798_376_400) // Sun 27 Dec 2026, 13:00 in London
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    func build(_ arguments: [String: String]) throws -> BillBuild {
        try BillBuild(from: arguments, now: Self.now, calendar: Self.calendar)
    }

    func day(_ text: String) -> Date { ProposedDate.parse(text, timeZone: Self.calendar.timeZone)! }

    @Test func readsEachField() throws {
        let bill = try build(["title": " Car\ninsurance ", "kind": "Insurance", "due": "2027-03-03", "repeats": "yearly"])
        #expect(bill.title == "Car insurance" && bill.kind == .insurance && bill.repeats == .yearly)
        #expect(bill.due == day("2027-03-03"))
        #expect(bill.draft == ReminderDraft(title: "Car insurance", due: day("2027-03-03"), dueHasTime: false, repeats: .yearly))
        #expect(bill.extras == DueExtras(kind: .insurance))
        #expect(try build(["title": "Council tax", "kind": "bill", "due": "2026-12-27", "repeats": "monthly"]).due == day("2026-12-27"))
    }

    @Test func howOftenFollowsTheKindWhenNotSaid() throws {
        #expect(try build(["title": "MOT", "kind": "mot", "due": "2027-06-01"]).repeats == .yearly)
        #expect(try build(["title": "Water", "kind": "bill", "due": "2027-01-05"]).repeats == .never)
        #expect(try build(["title": "Streaming", "kind": "subscription", "due": "2027-01-05", "repeats": "Monthly"]).repeats == .monthly)
        #expect(try build(["title": "Gym", "kind": "subscription", "due": "2027-01-05", "repeats": "every 3 months"]).repeats == .quarterly)
        // Once only, whatever is said.
        #expect(try build(["title": "Passport", "kind": "passport", "due": "2030-04-01", "repeats": "yearly"]).repeats == .never)
        #expect(try build(["title": "Music trial", "kind": "Free trial", "due": "2027-01-10", "repeats": "monthly"]).repeats == .never)
    }

    @Test func onlyTheKindsBillsAndRenewalsKeeps() throws {
        #expect(BillBuild.kinds == [.bill, .mot, .insurance, .passport, .renewal, .subscription, .trial])
        #expect(try build(["title": "Breakdown cover", "kind": "Other renewal", "due": "2027-02-01"]).kind == .renewal)
        for kind in ["library", "lent", "waiting", "loan"] {
            #expect(throws: BillBuild.Problem.badKind(kind)) { try build(["title": "Books", "kind": kind, "due": "2027-01-05"]) }
        }
    }

    @Test func eachProblem() throws {
        #expect(throws: BillBuild.Problem.noTitle) { try build(["title": "  ", "kind": "bill", "due": "2027-01-05"]) }
        #expect(throws: BillBuild.Problem.badKind("")) { try build(["title": "Rent", "due": "2027-01-05"]) }
        #expect(throws: BillBuild.Problem.noDate("")) { try build(["title": "Rent", "kind": "bill"]) }
        #expect(throws: BillBuild.Problem.noDate("next month")) { try build(["title": "Rent", "kind": "bill", "due": "next month"]) }
        #expect(throws: BillBuild.Problem.past("2026-12-26")) { try build(["title": "Rent", "kind": "bill", "due": "2026-12-26"]) }
        for problem in [BillBuild.Problem.noTitle, .badKind(""), .badKind("loan"), .noDate(""), .noDate("x"), .past("x"), .already] {
            #expect(!problem.reason.isEmpty)
        }
    }

    @Test func aSubscriptionKeepsItsServiceAndNothingHasAPrice() throws {
        let bill = try build(["title": "Streaming", "kind": "subscription", "due": "2027-01-05", "repeats": "monthly", "price": "9.99"])
        #expect(bill.extras.service == "Streaming" && bill.extras.price == nil)
        let tool = try #require(ToolDescriptor.descriptor(BuildTools.bill))
        let action = ProposedAction(tool: BuildTools.bill, arguments: ["title": "Streaming", "kind": "subscription", "due": "2027-01-05", "price": "9.99"])
        #expect(tool.arguments["price"] == nil && action.keepingDeclaredArguments.arguments["price"] == nil)
    }

    @Test func knowsOneAlreadyThere() throws {
        let bill = try build(["title": "council tax", "kind": "bill", "due": "2027-01-05"])
        let there = FamilyReminder(id: "r1", title: "Council tax", due: Self.now, listID: "l1", listTitle: "Bills and renewals", repeats: .monthly)
        #expect(bill.isAlready(in: [there]))
        var done = there
        done.isDone = true
        var elsewhere = there
        elsewhere.listTitle = "Home"
        #expect(!bill.isAlready(in: [done, elsewhere]))
    }

    @Test func theCard() throws {
        let bill = try build(["title": "Car insurance", "kind": "insurance", "due": "2027-03-03", "repeats": "yearly"])
        #expect(bill.sentence(calendar: Self.calendar) == "Add Car insurance to Bills and renewals: insurance, runs out Wed 3 Mar 2027, every year.")
        let mot = try build(["title": "MOT", "kind": "mot", "due": "2027-06-01"])
        #expect(mot.sentence(calendar: Self.calendar) == "Add MOT to Bills and renewals: MOT, runs out Tue 1 Jun 2027, every year.")
        let rent = try build(["title": "Rent", "kind": "bill", "due": "2027-01-05"])
        #expect(rent.sentence(calendar: Self.calendar) == "Add Rent to Bills and renewals: bill, is due Tue 5 Jan 2027.")
    }

    @Test func followsTheRemindersGrant() throws {
        let action = ProposedAction(tool: BuildTools.bill, arguments: ["title": "Rent", "kind": "bill", "due": "2027-01-05"])
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: .reminders)
        guard case .denied = ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) else {
            Issue.record("Read only let a bill through")
            return
        }
        policy.set(Grant(access: .readWrite), for: .reminders)
        #expect(ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) == .needsConfirmation)
        policy.set(Grant(access: .readWrite, approvals: [BuildTools.bill: .allowAndTell]), for: .reminders)
        #expect(ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) == .runAndTell)
        for proposer in [Proposer.cloudBrain, .macApp, .pastedAnswer] {
            #expect(ActionValidator.decide(action, policy: policy, from: proposer) == .needsConfirmation)
        }
    }
}
