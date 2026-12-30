import Foundation
@testable import InglenookCore
import Testing

/// "Ask AI to build it" for people, chores and bills: what each screen asks, and the three actions
/// it asks for. The names are invented.
@Suite("Ask AI to build it: people, chores and bills") struct AskToBuildTests {
    @Test func eachNewScreenAsksForItsOwnAction() throws {
        let person = try #require(AskToBuild.person(named: nil).prompt("Percy, born May 2019, likes dinosaurs"))
        #expect(person.contains(BuildTools.person) && person.contains("Percy, born May 2019"))
        let more = try #require(AskToBuild.person(named: "Robin").prompt("likes swimming"))
        #expect(more.contains("Robin's profile") && more.contains("with name Robin"))
        let chores = try #require(AskToBuild.chores(person: nil).prompt("bins on Thursdays"))
        #expect(chores.contains(BuildTools.chore) && !chores.contains(" for "))
        let samsChores = try #require(AskToBuild.chores(person: "Sam").prompt("feeds the cat"))
        #expect(samsChores.contains("chores for Sam") && samsChores.contains("Sam in person"))
        let bills = try #require(AskToBuild.bills.prompt("car insurance renews on 3 March"))
        #expect(bills.contains(BuildTools.bill) && bills.contains("Leave out prices"))
    }

    @Test func nothingTypedAsksNothing() throws {
        for build in [AskToBuild.person(named: nil), .person(named: "Robin"), .chores(person: nil), .bills, .aim] {
            #expect(build.prompt(" \n ") == nil)
            #expect(!build.placeholder.isEmpty)
            #expect(try #require(build.prompt(String(repeating: "a", count: 5000))).count < 1200)
        }
    }

    @Test func eachIsDecidedByItsOwnSource() {
        #expect(AskToBuild.person(named: nil).connector == .profiles)
        #expect(AskToBuild.chores(person: "Sam").connector == .reminders)
        #expect(AskToBuild.bills.connector == .reminders)
        #expect(ToolDescriptor.descriptor(BuildTools.person)?.connector == .profiles)
        #expect(ToolDescriptor.descriptor(BuildTools.chore)?.connector == .reminders)
        #expect(ToolDescriptor.descriptor(BuildTools.bill)?.connector == .reminders)
    }

    /// Michael, 27 Dec 2026: a brain may suggest a chore's stars, 1 to 5, but never a bill's price,
    /// so a price isn't declared, and a brain that sends one has it dropped unread.
    @Test func starsButNoPrice() throws {
        let chore = try #require(ToolDescriptor.descriptor(BuildTools.chore))
        let bill = try #require(ToolDescriptor.descriptor(BuildTools.bill))
        #expect(chore.arguments["stars"] != nil && bill.arguments["price"] == nil)
        let sent = ProposedAction(tool: BuildTools.bill, arguments: ["title": "Car insurance", "kind": "insurance",
                                                                    "due": "2027-03-03", "price": "420"])
        #expect(sent.keepingDeclaredArguments.arguments["price"] == nil)
        let chores = ProposedAction(tool: BuildTools.chore, arguments: ["title": "Bins", "repeats": "weekly", "stars": "5"])
        #expect(chores.keepingDeclaredArguments.arguments["stars"] == "5")
        #expect(try #require(AskToBuild.chores(person: nil).prompt("bins")).contains("in stars"))
    }

    @Test func everyArgumentHasAGuidedField() {
        for id in [BuildTools.person, BuildTools.chore, BuildTools.bill, AimBuild.tool] {
            for name in ToolDescriptor.descriptor(id)?.arguments.keys.sorted() ?? [] {
                #expect(GuidedActionFields.names.contains(name), "\(id) has \(name) with no guided field")
            }
        }
    }

    /// A person always waits for a tap, whatever the grant (rule 4), since a wrong allergy is worse
    /// than none. Chores and bills follow the Reminders grant.
    @Test func aPersonAlwaysWaits() {
        let person = ProposedAction(tool: BuildTools.person, arguments: ["name": "Percy", "stage": "child"])
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: .profiles)
        guard case .denied = ActionValidator.decide(person, policy: policy, from: .onDeviceBrain) else {
            Issue.record("Read only let a person through")
            return
        }
        policy.set(Grant(access: .readWrite, approvals: [BuildTools.person: .allowAndTell], cloudMayAct: true), for: .profiles)
        #expect(ToolDescriptor.descriptor(BuildTools.person)?.mayRunWithoutAsking == false)
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .macApp, .pastedAnswer] {
            #expect(ActionValidator.decide(person, policy: policy, from: proposer) == .needsConfirmation)
        }
    }

    @Test func choresAndBillsFollowTheRemindersGrant() {
        let chore = ProposedAction(tool: BuildTools.chore, arguments: ["title": "Bins", "repeats": "weekly"])
        let bill = ProposedAction(tool: BuildTools.bill, arguments: ["title": "MOT", "kind": "mot", "due": "2027-06-01"])
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite), for: .reminders)
        for action in [chore, bill] {
            #expect(ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) == .needsConfirmation)
            #expect(ActionValidator.decide(action, policy: policy, from: .macApp) == .needsConfirmation)
        }
        policy.set(Grant(access: .readWrite, approvals: [BuildTools.chore: .allowAndTell, BuildTools.bill: .allowAndTell]),
                   for: .reminders)
        for action in [chore, bill] {
            #expect(ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) == .runAndTell)
            #expect(ActionValidator.decide(action, policy: policy, from: .cloudBrain) == .needsConfirmation)
        }
        policy.set(Grant(access: .readWrite, approvals: [BuildTools.chore: .never]), for: .reminders)
        #expect(ActionValidator.decide(chore, policy: policy, from: .onDeviceBrain) == .denied("Reminders is set to never allow this"))
    }
}
