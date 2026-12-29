import Foundation
import Testing
@testable import InglenookCore

/// Ask can add to Inglenook's own shopping list, checked against the Meals grant like any change.
@Suite("Shopping from Ask")
struct ShoppingToolTests {
    func policy(_ access: AccessLevel, approval: Approval? = nil) -> AccessPolicy {
        var grant = Grant(access: access)
        if let approval { grant.approvals[MealProposal.shopTool] = approval }
        return AccessPolicy(grants: [.meals: grant])
    }

    let action = ProposedAction(tool: MealProposal.shopTool, arguments: ["text": "milk, eggs\nbread"])

    @Test func isAMealsWriteThatOnlyAdds() throws {
        let tool = try #require(ToolDescriptor.descriptor(MealProposal.shopTool))
        #expect(tool.connector == .meals)
        #expect(tool.effect == .write)
        #expect(tool.mayRunWithoutAsking)
        #expect(Set(tool.arguments.keys).isSubset(of: Set(GuidedActionFields.names)))
    }

    @Test func followsTheMealsGrant() {
        if case .denied = ActionValidator.decide(action, policy: policy(.read), from: .onDeviceBrain) {} else {
            Issue.record("Meals at read only must refuse it")
        }
        #expect(ActionValidator.decide(action, policy: policy(.readWrite), from: .onDeviceBrain) == .needsConfirmation)
        #expect(ActionValidator.decide(action, policy: policy(.readWrite, approval: .allowAndTell), from: .onDeviceBrain) == .runAndTell)
        if case .denied = ActionValidator.decide(action, policy: policy(.readWrite, approval: .never), from: .onDeviceBrain) {} else {
            Issue.record("Never must refuse it")
        }
        // A pasted answer's always waits.
        #expect(ActionValidator.decide(action, policy: policy(.readWrite, approval: .allowAndTell), from: .pastedAnswer) == .needsConfirmation)
    }

    @Test func readsSeveralThingsAndSaysThem() throws {
        let names = try MealProposal.shopping(from: action.arguments)
        #expect(names == ["milk", "eggs", "bread"])
        #expect(MealProposal.shoppingSentence(names) == "Add to the shopping list: milk, eggs and bread")
        #expect(throws: MealProposal.Problem.noShopping) { try MealProposal.shopping(from: ["text": " , "]) }
        let many = (1...30).map { "thing \($0)" }.joined(separator: ",")
        #expect(try MealProposal.shopping(from: ["text": many]).count == MealProposal.maxShoppingItems)
        #expect(try MealProposal.shopping(from: ["text": "Milk, milk"]) == ["Milk"])
    }

    @Test func addsOnceAndUndoesOnlyWhatItAdded() {
        var list = GroceryList()
        list.add("Milk", reason: .added(by: nil))
        let outcome = list.add(["milk", "eggs", "bread"], reason: .ask)
        #expect(outcome.added.count == 2)
        #expect(outcome.already == ["Milk"])
        #expect(list.items.count == 3)
        #expect(ShoppingWords.done(added: 2, already: outcome.already) == "Added 2 things to the shopping list. Milk was on it already.")
        if let bread = list.items.first(where: { $0.name == "bread" }) { list.tick(bread.id) }
        list.removeUnticked(outcome.added)
        #expect(list.items.map(\.name) == ["Milk", "bread"])
        #expect(GroceryReason.ask.text == "Added from the conversation")
    }
}
